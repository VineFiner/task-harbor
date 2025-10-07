import Vapor
import Fluent
import TaskHarborCore

struct WebhookConfigDTO: Content {
    var id: UUID?
    var provider: String
    var secret: String
    var repoId: UUID
}
extension WebhookConfig {
    func toDTO() -> WebhookConfigDTO {
        .init(id: id, provider: provider, secret: secret, repoId: repoId)
    }
}

struct WebhookConfigsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let g = routes.grouped("api", "v1", "webhooks", "configs")
        g.get(use: list)
        g.post(use: create)
        g.group(":id") { r in
            r.get(use: get)
            r.put(use: update)
            r.delete(use: delete)
        }
    }
    func list(req: Request) async throws -> [WebhookConfigDTO] {
        let items = try await WebhookConfig.query(on: req.db).all()
        return items.map { $0.toDTO() }
    }
    func create(req: Request) async throws -> WebhookConfigDTO {
        let dto = try req.content.decode(WebhookConfigDTO.self)
        let m = WebhookConfig(provider: dto.provider, secret: dto.secret, repoId: dto.repoId)
        try await m.save(on: req.db)
        return m.toDTO()
    }
    func get(req: Request) async throws -> WebhookConfigDTO {
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await WebhookConfig.find(id, on: req.db) else { throw Abort(.notFound) }
        return m.toDTO()
    }
    func update(req: Request) async throws -> WebhookConfigDTO {
        let dto = try req.content.decode(WebhookConfigDTO.self)
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await WebhookConfig.find(id, on: req.db) else { throw Abort(.notFound) }
        m.provider = dto.provider
        m.secret = dto.secret
        m.repoId = dto.repoId
        try await m.save(on: req.db)
        return m.toDTO()
    }
    func delete(req: Request) async throws -> HTTPStatus {
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await WebhookConfig.find(id, on: req.db) else { throw Abort(.notFound) }
        try await m.delete(on: req.db)
        return .noContent
    }
}