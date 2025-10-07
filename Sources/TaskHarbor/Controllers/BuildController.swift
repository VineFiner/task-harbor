import Vapor
import Fluent
import TaskHarborCore

struct BuildController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let builds = routes.grouped("api", "v1", "builds")
        builds.get(use: listBuilds)
        builds.post("trigger", use: triggerBuild)
        builds.get(":id", "status", use: getStatus)
        builds.get(":id", use: getBuild)
        builds.get(":id", "logs", use: getLogs)
        builds.delete(":id", use: cancel)
        builds.post(":id", "restart", use: restart)
        // Artifacts APIs
        builds.get(":id", "artifacts", use: listArtifacts)
        builds.post(":id", "artifacts", use: uploadArtifact)
        builds.get(":id", "artifacts", ":artifactId", "download", use: downloadArtifact)
    }

    func triggerBuild(_ req: Request) async throws -> BuildResponse {
        let input = try req.content.decode(BuildTriggerRequest.self)
        // 基础校验：避免空字符串
        guard !input.repository.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !input.branch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !input.commit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw Abort(.badRequest, reason: "repository/branch/commit 不能为空") }

        let build = Build()
        build.repository = input.repository
        build.branch = input.branch
        build.commit = input.commit
        build.workflowName = input.workflow ?? "default"
        build.status = BuildStatus.queued.rawValue
        build.environment = input.environment
        // 环境区分（dev/prod等），默认 dev
        build.profile = {
            let v = (input as BuildTriggerRequest).profile?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (v?.isEmpty == false ? v : "dev")
        }()

        try await build.save(on: req.db)
        // metrics
        await req.application.metrics.inc("builds_triggered_total")

        // 入队到 BuildQueue
        let queue = req.application.buildQueue
        let id = build.id!
        _ = await queue.enqueue(.init(id: id, repository: build.repository, branch: build.branch, commit: build.commit))
        let pos = await queue.position(of: id) ?? 0

        return BuildResponse(
            buildId: id,
            status: .queued,
            createdAt: Date(),
            queuePosition: pos
        )
    }

    func getStatus(_ req: Request) async throws -> BuildStatusResponse {
        guard let id = req.parameters.get("id", as: UUID.self),
              let build = try await Build.find(id, on: req.db) else {
            throw Abort(.notFound)
        }

        // 从队列查询实时状态与时间
        let (qState, qStarted, _) = await req.application.buildQueue.status(of: id)
        let mapped = qState.flatMap { QueueState in
            switch QueueState {
            case .queued: return BuildStatus.queued
            case .running: return BuildStatus.running
            case .success: return BuildStatus.success
            case .failed: return BuildStatus.failed
            case .cancelled: return BuildStatus.cancelled
            }
        } ?? (BuildStatus(rawValue: build.status) ?? .queued)

        let progress: Int
        switch mapped {
        case .queued: progress = 0
        case .running: progress = 10 // 占位，后续由引擎回填
        case .success, .failed, .cancelled: progress = 100
        }

        return BuildStatusResponse(
            buildId: build.id!,
            status: mapped,
            progress: .init(percent: progress),
            startedAt: qStarted ?? build.startedAt,
            estimatedCompletion: nil
        )
    }

    func getLogs(_ req: Request) async throws -> LogSlice {
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Abort(.badRequest) }
        let offset = (try? req.query.get(Int.self, at: "offset")) ?? 0
        let limit = (try? req.query.get(Int.self, at: "limit")) ?? 200
        return try await req.application.logFiles.read(buildID: id, offset: max(0, offset), limit: max(1, min(1000, limit)))
    }

    func cancel(_ req: Request) async throws -> HTTPStatus {
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Abort(.badRequest) }

        // 队列取消
        await req.application.buildQueue.cancel(id)

        // 更新数据库状态
        guard let build = try await Build.find(id, on: req.db) else { return .ok }
        build.status = BuildStatus.cancelled.rawValue
        build.completedAt = Date()
        try await build.save(on: req.db)
        await req.application.metrics.inc("builds_cancelled_total")
        return .ok
    }

    // 获取构建详情（嵌套 jobs/steps/artifacts）
    func getBuild(_ req: Request) async throws -> BuildDetailResponse {
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Abort(.badRequest) }
        guard let build = try await Build.find(id, on: req.db) else { throw Abort(.notFound) }

        // 读取 jobs
        let jobs = try await BuildJob.query(on: req.db).filter(\BuildJob.$build.$id == id).all()
        // 读取 steps
        let jobIds = jobs.compactMap { $0.id }
        let steps = try await BuildStep.query(on: req.db).filter(\BuildStep.$job.$id ~~ jobIds).all()
        // 读取 artifacts
        let artifacts = try await Artifact.query(on: req.db).filter(\Artifact.$build.$id == id).all()

        // 组装嵌套
        let stepGroups = Dictionary(grouping: steps, by: { $0.$job.id })
        let jobDTOs: [BuildJobDTO] = jobs.compactMap { job in
            guard let jid = job.id else { return nil }
            let jobSteps = stepGroups[jid] ?? []
            return BuildJobDTO(
                id: jid,
                key: job.key,
                name: job.name,
                status: job.status,
                startedAt: job.startedAt,
                completedAt: job.completedAt,
                errorMessage: job.errorMessage,
                steps: jobSteps.sorted { $0.index < $1.index }.map {
                    BuildStepDTO(
                        id: $0.id!,
                        index: $0.index,
                        name: $0.name,
                        run: $0.run,
                        uses: $0.uses,
                        status: $0.status,
                        startedAt: $0.startedAt,
                        completedAt: $0.completedAt,
                        exitCode: $0.exitCode,
                        errorMessage: $0.errorMessage
                    )
                }
            )
        }

        let artifactDTOs = artifacts.map {
            ArtifactDTO(id: $0.id!, name: $0.name, path: $0.path, contentType: $0.contentType, size: $0.size)
        }

        let status = BuildStatus(rawValue: build.status) ?? .queued
        return BuildDetailResponse(
            id: id,
            repository: build.repository,
            branch: build.branch,
            commit: build.commit,
            workflow: build.workflowName,
            status: status,
            environment: build.environment ?? [:],
            createdAt: build.createdAt,
            updatedAt: build.updatedAt,
            startedAt: build.startedAt,
            completedAt: build.completedAt,
            errorMessage: build.errorMessage,
            jobs: jobDTOs,
            artifacts: artifactDTOs
        )
    }

    func restart(_ req: Request) async throws -> BuildResponse {
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Abort(.badRequest) }
        guard let original = try await Build.find(id, on: req.db) else { throw Abort(.notFound) }

        let current = BuildStatus(rawValue: original.status) ?? .queued
        // 仅允许终态重启
        guard current == .success || current == .failed || current == .cancelled else {
            throw Abort(.conflict, reason: "Build is not in terminal state")
        }

        // 复制参数创建新构建
        let newBuild = Build()
        newBuild.repository = original.repository
        newBuild.branch = original.branch
        newBuild.commit = original.commit
        newBuild.workflowName = original.workflowName
        newBuild.environment = original.environment
        newBuild.profile = original.profile
        newBuild.status = BuildStatus.queued.rawValue
        try await newBuild.save(on: req.db)

        // 入队
        let newId = try newBuild.requireID()
        _ = await req.application.buildQueue.enqueue(.init(id: newId,
                                                           repository: newBuild.repository,
                                                           branch: newBuild.branch,
                                                           commit: newBuild.commit))
        let pos = await req.application.buildQueue.position(of: newId) ?? 0

        await req.application.metrics.inc("builds_triggered_total")
        return BuildResponse(buildId: newId, status: .queued, createdAt: Date(), queuePosition: pos)
    }

    // 列出构建的制品
    func listArtifacts(_ req: Request) async throws -> [ArtifactDTO] {
        guard let id = req.parameters.get("id", as: UUID.self) else { throw Abort(.badRequest) }
        let items = try await Artifact.query(on: req.db)
            .filter(\Artifact.$build.$id == id)
            .sort(\Artifact.$name, .ascending)
            .all()
        return items.compactMap { art in
            guard let aid = art.id else { return nil }
            return ArtifactDTO(id: aid, name: art.name, path: art.path, contentType: art.contentType, size: art.size)
        }
    }

    // 下载某个制品
    func downloadArtifact(_ req: Request) async throws -> Response {
        guard let _ = req.parameters.get("id", as: UUID.self),
              let artifactId = req.parameters.get("artifactId", as: UUID.self),
              let art = try await Artifact.find(artifactId, on: req.db) else {
            throw Abort(.notFound)
        }
        let fileURL = URL(fileURLWithPath: art.path)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw Abort(.notFound, reason: "artifact file not found")
        }
        let data = try Data(contentsOf: fileURL)
        var headers = HTTPHeaders()
        if let ct = art.contentType {
            headers.replaceOrAdd(name: .contentType, value: ct)
        }
        headers.replaceOrAdd(name: .contentDisposition, value: "attachment; filename=\"\(fileURL.lastPathComponent)\"")
        return Response(status: .ok, headers: headers, body: .init(data: data))
    }

    // 上传并登记制品
    func uploadArtifact(_ req: Request) async throws -> ArtifactDTO {
        struct UploadPayload: Content { let file: File }

        // 校验 build
        guard let buildId = req.parameters.get("id", as: UUID.self),
              let build = try await Build.find(buildId, on: req.db) else {
            throw Abort(.notFound, reason: "build not found")
        }

        // 必须为 multipart/form-data
        guard let ct = req.headers.contentType, ct.type == "multipart" else {
            throw Abort(.unsupportedMediaType, reason: "multipart/form-data required")
        }

        // 解码文件
        let payload = try req.content.decode(UploadPayload.self)
        let file = payload.file

        // 保存到 data/artifacts/{buildId}/
        let workdir = req.application.directory.workingDirectory
        let dirURL = URL(fileURLWithPath: workdir)
            .appendingPathComponent("data", isDirectory: true)
            .appendingPathComponent("artifacts", isDirectory: true)
            .appendingPathComponent(buildId.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let filename = file.filename
        let fileURL = dirURL.appendingPathComponent(filename, isDirectory: false)

        // 将 ByteBuffer 转 Data
        let buffer = file.data
        let data = Data(buffer.readableBytesView)
        try data.write(to: fileURL, options: .atomic)

        // 入库
        let art = Artifact()
        art.$build.id = try build.requireID()
        art.name = filename
        art.path = fileURL.path
        art.contentType = file.contentType?.description
        art.size = data.count
        try await art.save(on: req.db)

        return ArtifactDTO(id: try art.requireID(),
                           name: art.name,
                           path: art.path,
                           contentType: art.contentType,
                           size: art.size)
    }
}

// MARK: - DTOs used in responses

struct LogResponse: Content {
    let lines: [String]
}

struct BuildProgress: Content {
    let percent: Int
}

// 列表返回 DTO
struct BuildListItem: Content {
    let id: UUID
    let repository: String
    let branch: String
    let commit: String
    let workflow: String
    let status: String
    let createdAt: Date?
    let startedAt: Date?
    let completedAt: Date?
}

struct BuildListResponse: Content {
    let items: [BuildListItem]
    let page: Int
    let size: Int
    let total: Int
}

// 列表查询
extension BuildController {
    func listBuilds(_ req: Request) async throws -> BuildListResponse {
        struct Query: Decodable {
            let repository: String?
            let branch: String?
            let status: String?
            let page: Int?
            let size: Int?
        }
        let q = try req.query.decode(Query.self)
        let page = max(1, q.page ?? 1)
        let size = min(100, max(1, q.size ?? 20))
        let offset = (page - 1) * size

        // 基础查询 + 过滤
        var base = Build.query(on: req.db)
        if let repo = q.repository, !repo.isEmpty {
            base = base.filter(\Build.$repository == repo)
        }
        if let br = q.branch, !br.isEmpty {
            base = base.filter(\Build.$branch == br)
        }
        if let st = q.status, !st.isEmpty {
            base = base.filter(\Build.$status == st)
        }

        // 总数
        let total = try await base.count()

        // 项目（按创建时间倒序，带分页）
        var listQuery = Build.query(on: req.db)
        if let repo = q.repository, !repo.isEmpty {
            listQuery = listQuery.filter(\Build.$repository == repo)
        }
        if let br = q.branch, !br.isEmpty {
            listQuery = listQuery.filter(\Build.$branch == br)
        }
        if let st = q.status, !st.isEmpty {
            listQuery = listQuery.filter(\Build.$status == st)
        }
        let items = try await listQuery
            .sort(\Build.$createdAt, .descending)
            .range(offset..<(offset + size))
            .all()

        let dtos = items.compactMap { b -> BuildListItem? in
            guard let bid = b.id else { return nil }
            return BuildListItem(
                id: bid,
                repository: b.repository,
                branch: b.branch,
                commit: b.commit,
                workflow: b.workflowName,
                status: b.status,
                createdAt: b.createdAt,
                startedAt: b.startedAt,
                completedAt: b.completedAt
            )
        }
        return BuildListResponse(items: dtos, page: page, size: size, total: total)
    }
}
