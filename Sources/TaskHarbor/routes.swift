import Fluent
import Vapor

func routes(_ app: Application) throws {
    app.get { req async throws in
        try await req.view.render("index", ["title": "Hello Vapor!"])
    }

    app.get("hello") { req async -> String in
        "Hello, world!"
    }

    app.get("health") { req async -> String in
        "OK"
    }

    // Health endpoints
    app.get("health", "live") { req async -> HTTPStatus in
        .ok
    }
    app.get("health", "ready") { req async -> HTTPStatus in
        // DB 可达 + 工作区可写 + 磁盘可用阈值
        do {
            _ = try await WebhookEvent.query(on: req.db).count()
        } catch {
            return .serviceUnavailable
        }
        guard req.application.workspaces.isWritable() else { return .serviceUnavailable }
        let ratio = req.application.fsHealth.diskAvailableRatio(at: req.application.directory.workingDirectory) ?? 0.0
        let threshold = Double(Int(ProcessInfo.processInfo.environment["DISK_READY_THRESHOLD_PERCENT"] ?? "") ?? 10) / 100.0
        return ratio > threshold ? .ok : .serviceUnavailable
    }

    try app.register(collection: TodoController())
    try app.register(collection: BuildController())

    // /metrics（阶段8）
    app.get("metrics") { req async throws -> Response in
        let body = await req.application.metrics.renderPrometheus()
        var headers = HTTPHeaders()
        headers.replaceOrAdd(name: .contentType, value: "text/plain; version=0.0.4")
        return Response(status: .ok, headers: headers, body: .init(string: body))
    }
    try app.register(collection: WorkflowController())
    try app.register(collection: WebhookController())
    try app.register(collection: LogStreamController())
    try app.register(collection: TemplateController())
    try app.register(collection: RepositoriesController())
    try app.register(collection: CredentialsController())
    try app.register(collection: WebhookConfigsController())
}
