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
        .ok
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
}
