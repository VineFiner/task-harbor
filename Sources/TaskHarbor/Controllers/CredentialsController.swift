import Vapor
import Fluent
import TaskHarborCore

struct CredentialDTO: Content {
    var id: UUID?
    var type: String
    var username: String?
    var secret: String?
    var sshKeyPath: String?
}
extension Credential {
    func toDTO() -> CredentialDTO {
        .init(id: id, type: type, username: username, secret: secret, sshKeyPath: sshKeyPath)
    }
}

struct CredentialsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let g = routes.grouped("api", "v1", "credentials")
        g.get(use: list)
        g.post(use: create)
        g.group(":id") { r in
            r.get(use: get)
            r.put(use: update)
            r.delete(use: delete)
        }
    }
    func list(req: Request) async throws -> [CredentialDTO] {
        let items = try await Credential.query(on: req.db).all()
        return items.map { $0.toDTO() }
    }
    func create(req: Request) async throws -> CredentialDTO {
        let dto = try req.content.decode(CredentialDTO.self)
        let m = Credential(type: CredentialType(rawValue: dto.type) ?? .token,
                           username: dto.username, secret: dto.secret, sshKeyPath: dto.sshKeyPath)
        try await m.save(on: req.db)
        return m.toDTO()
    }
    func get(req: Request) async throws -> CredentialDTO {
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await Credential.find(id, on: req.db) else { throw Abort(.notFound) }
        return m.toDTO()
    }
    func update(req: Request) async throws -> CredentialDTO {
        let dto = try req.content.decode(CredentialDTO.self)
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await Credential.find(id, on: req.db) else { throw Abort(.notFound) }
        m.type = (CredentialType(rawValue: dto.type) ?? .token).rawValue
        m.username = dto.username
        m.secret = dto.secret
        m.sshKeyPath = dto.sshKeyPath
        try await m.save(on: req.db)
        return m.toDTO()
    }
    func delete(req: Request) async throws -> HTTPStatus {
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await Credential.find(id, on: req.db) else { throw Abort(.notFound) }
        try await m.delete(on: req.db)
        return .noContent
    }
}
