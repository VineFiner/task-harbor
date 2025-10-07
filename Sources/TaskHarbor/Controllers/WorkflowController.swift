import Vapor
import TaskHarborCore

// 列表接口已实现：GET /api/v1/workflows?repository=...
// 增加上传/下载/删除
struct WorkflowController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let g = routes.grouped("api", "v1", "workflows")
        g.get(use: list)
        g.post(use: upload)
        g.group(":workflow") { r in
            r.get(use: download)
            r.delete(use: remove)
        }
    }

    struct ListResponse: Content { let workflows: [String] }
    func list(req: Request) async throws -> ListResponse {
        guard let repo = req.query[String.self, at: "repository"], !repo.isEmpty else {
            throw Abort(.badRequest, reason: "missing repository")
        }
        let dir = workflowsDir(for: repo, on: req)
        let fm = FileManager.default
        var names: [String] = []
        if fm.fileExists(atPath: dir.path) {
            let files = try fm.contentsOfDirectory(atPath: dir.path)
            names = files.compactMap { $0.hasSuffix(".yaml") ? String($0.dropLast(5)) : nil }
        }
        return .init(workflows: names)
    }

    struct UploadBody: Content {
        let repository: String
        let name: String
        let content: String // yaml 文本
    }
    func upload(req: Request) async throws -> HTTPStatus {
        let body = try req.content.decode(UploadBody.self)
        // 幂等控制（可选）：仅在 FEATURE_IDEMPOTENCY_ENABLED 开启且请求带 Idempotency-Key 时生效
        if (ProcessInfo.processInfo.environment["FEATURE_IDEMPOTENCY_ENABLED"] ?? "").lowercased() == "true",
           let key = req.headers.first(name: "Idempotency-Key") {
            let method = req.method.rawValue
            let path = req.url.path
            // 简单请求指纹：repo+name+content 的 sha256（用 Data().hashValue 替代也可；此处用简化拼接）
            let fingerprint = "\(body.repository)|\(body.name)|\(body.content)".data(using: .utf8)?.base64EncodedString()
            let svc = IdempotencyService(db: req.db)
            if let _ = try await svc.find(key: key, method: method, path: path, requestHash: fingerprint) {
                // 已处理过，直接返回已创建
                return .created
            }
            // 继续正常处理，完成后落库
            let dir = workflowsDir(for: body.repository, on: req)
            try FileManager.default.createDirectory(atPath: dir.path, withIntermediateDirectories: true, attributes: nil)
            let fileURL = dir.appendingPathComponent("\(body.name).yaml")
            try body.content.write(to: fileURL, atomically: true, encoding: .utf8)
            try await svc.store(key: key, method: method, path: path, requestHash: fingerprint, responseBody: nil)
            return .created
        }

        // 默认（不开启幂等）路径：保持原行为
        let dir = workflowsDir(for: body.repository, on: req)
        try FileManager.default.createDirectory(atPath: dir.path, withIntermediateDirectories: true, attributes: nil)
        let fileURL = dir.appendingPathComponent("\(body.name).yaml")
        try body.content.write(to: fileURL, atomically: true, encoding: .utf8)
        return .created
    }

    func download(req: Request) async throws -> Response {
        guard let repo = req.query[String.self, at: "repository"], !repo.isEmpty else {
            throw Abort(.badRequest, reason: "missing repository")
        }
        guard let name = req.parameters.get("workflow"), !name.isEmpty else {
            throw Abort(.badRequest, reason: "missing workflow")
        }
        let fileURL = workflowsDir(for: repo, on: req).appendingPathComponent("\(name).yaml")
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw Abort(.notFound) }
        let data = try Data(contentsOf: fileURL)
        let res = Response(status: .ok)
        res.headers.replaceOrAdd(name: .contentType, value: "text/yaml")
        res.body = .init(data: data)
        return res
    }

    func remove(req: Request) async throws -> HTTPStatus {
        guard let repo = req.query[String.self, at: "repository"], !repo.isEmpty else {
            throw Abort(.badRequest, reason: "missing repository")
        }
        guard let name = req.parameters.get("workflow"), !name.isEmpty else {
            throw Abort(.badRequest, reason: "missing workflow")
        }
        let fileURL = workflowsDir(for: repo, on: req).appendingPathComponent("\(name).yaml")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
        return .noContent
    }

    private func workflowsDir(for repo: String, on req: Request) -> URL {
        return RepositoryPathResolver.workflowsDir(app: req.application, repo: repo)
    }
}