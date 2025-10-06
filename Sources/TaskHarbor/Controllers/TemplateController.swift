import Vapor
import TaskHarborCore
import Yams

struct TemplateController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let tpl = routes.grouped("api", "v1", "templates")
        tpl.post(":key", "materialize", use: materialize)
    }

    struct MaterializeRequest: Content {
        let repository: String
        let name: String
        // 额外参数，如 ["env:ANDROID_HOME": "/opt/android/sdk"]
        let options: [String:String]?
    }

    func materialize(_ req: Request) async throws -> HTTPStatus {
        guard let keyStr = req.parameters.get("key"),
              let key = TemplatesRegistry.TemplateKey(rawValue: keyStr) else {
            throw Abort(.badRequest, reason: "unknown template key")
        }
        let body = try req.content.decode(MaterializeRequest.self)
        guard !body.repository.isEmpty, !body.name.isEmpty else {
            throw Abort(.badRequest, reason: "repository 与 name 不能为空")
        }

        // 根据模板生成规范
        let spec = TemplatesRegistry.make(key, options: body.options ?? [:])
        // 编码为 YAML
        let encoder = YAMLEncoder()
        let yaml = try encoder.encode(spec)

        // 保存到 data/workflows/{repo}/{name}.yaml
        let workdir = req.application.directory.workingDirectory
        let dirURL = URL(fileURLWithPath: workdir)
            .appendingPathComponent("data", isDirectory: true)
            .appendingPathComponent("workflows", isDirectory: true)
            .appendingPathComponent(body.repository, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let fileURL = dirURL.appendingPathComponent("\(body.name).yaml", isDirectory: false)

        guard let data = yaml.data(using: .utf8) else {
            throw Abort(.internalServerError, reason: "YAML 编码失败")
        }
        try data.write(to: fileURL, options: .atomic)
        return .created
    }
}