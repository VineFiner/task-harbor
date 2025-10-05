import Vapor
import TaskHarborCore

struct WorkflowController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let wf = routes.grouped("api", "v1", "workflows")
        wf.post(use: createOrUpload)
        wf.get(":name", use: getWorkflow)
        wf.post("validate", use: validate)
    }

    func createOrUpload(_ req: Request) async throws -> HTTPStatus {
        struct WorkflowUploadRequest: Content {
            let repository: String
            let name: String
            let yaml: String
        }
        let body = try req.content.decode(WorkflowUploadRequest.self)
        guard !body.repository.isEmpty, !body.name.isEmpty else {
            throw Abort(.badRequest, reason: "repository 与 name 不能为空")
        }

        // 目标路径 data/workflows/{repo}/{name}.yaml （基于应用工作目录，避免 CWD 依赖）
        let workdir = req.application.directory.workingDirectory
        let dirURL = URL(fileURLWithPath: workdir).appendingPathComponent("data/workflows/\(body.repository)", isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let fileURL = dirURL.appendingPathComponent("\(body.name).yaml", isDirectory: false)

        guard let data = body.yaml.data(using: .utf8) else {
            throw Abort(.badRequest, reason: "无效的 YAML 编码")
        }
        try data.write(to: fileURL, options: .atomic)
        return .created
    }

    func getWorkflow(_ req: Request) async throws -> WorkflowResponse {
        // 路径参数 name + 查询参数 repository
        guard let name = req.parameters.get("name"),
              let repository = req.query[String.self, at: "repository"],
              !repository.isEmpty
        else {
            throw Abort(.badRequest, reason: "缺少 repository 或 name")
        }

        let workdir = req.application.directory.workingDirectory
        let dirURL = URL(fileURLWithPath: workdir).appendingPathComponent("data/workflows/\(repository)", isDirectory: true)
        let fileURL = dirURL.appendingPathComponent("\(name).yaml", isDirectory: false)

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw Abort(.notFound, reason: "workflow 文件不存在")
        }

        let yaml = try String(contentsOf: fileURL, encoding: .utf8)
        let manager = req.application.yamlValidator
        let spec = try manager.parse(yaml)

        let jobs = Array(spec.jobs.keys).sorted()
        return WorkflowResponse(name: spec.name, jobs: jobs)
    }

    func validate(_ req: Request) async throws -> ValidationResponse {
        struct WorkflowValidateRequest: Content { let yaml: String }
        let input = try req.content.decode(WorkflowValidateRequest.self)
        let manager = req.application.yamlValidator
        let result = manager.validate(input.yaml)
        let messages = result.errors.map { err in
            var msg = err.message
            if let l = err.line, let c = err.column {
                msg += " (line: \(l), column: \(c))"
            }
            return msg
        }
        return ValidationResponse(valid: result.valid, errors: messages)
    }
}

struct WorkflowResponse: Content {
    let name: String
    let jobs: [String]
}

struct ValidationResponse: Content {
    let valid: Bool
    let errors: [String]
}