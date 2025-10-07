import Vapor
import Fluent
import TaskHarborCore

struct RepoDTO: Content {
    var id: UUID?
    var name: String
    var url: String
    var defaultWorkflow: String?
    var credentialsId: UUID?
}
extension Repository {
    func toDTO() -> RepoDTO {
        .init(id: id, name: name, url: url, defaultWorkflow: defaultWorkflow, credentialsId: credentialsId)
    }
}

struct RepositoriesController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let g = routes.grouped("api", "v1", "repos")
        g.get(use: list)
        g.post(use: create)
        g.group(":id") { r in
            r.get(use: get)
            r.put(use: update)
            r.delete(use: delete)
            r.get("branches", use: branches)
        }
    }

    func list(req: Request) async throws -> [RepoDTO] {
        let items = try await Repository.query(on: req.db).all()
        return items.map { $0.toDTO() }
    }

    func create(req: Request) async throws -> RepoDTO {
        let dto = try req.content.decode(RepoDTO.self)
        let m = Repository(name: dto.name, url: dto.url, defaultWorkflow: dto.defaultWorkflow, credentialsId: dto.credentialsId)
        try await m.save(on: req.db)
        return m.toDTO()
    }

    func get(req: Request) async throws -> RepoDTO {
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await Repository.find(id, on: req.db) else {
            throw Abort(.notFound)
        }
        return m.toDTO()
    }

    func update(req: Request) async throws -> RepoDTO {
        let dto = try req.content.decode(RepoDTO.self)
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await Repository.find(id, on: req.db) else {
            throw Abort(.notFound)
        }
        m.name = dto.name
        m.url = dto.url
        m.defaultWorkflow = dto.defaultWorkflow
        m.credentialsId = dto.credentialsId
        try await m.save(on: req.db)
        return m.toDTO()
    }

    func delete(req: Request) async throws -> HTTPStatus {
        guard let id = req.parameters.get("id", as: UUID.self),
              let m = try await Repository.find(id, on: req.db) else {
            throw Abort(.notFound)
        }
        try await m.delete(on: req.db)
        return .noContent
    }

    // GET /api/v1/repos/:id/branches
    func branches(req: Request) async throws -> [String] {
        guard let id = req.parameters.get("id", as: UUID.self),
              let repo = try await Repository.find(id, on: req.db) else {
            throw Abort(.notFound)
        }
        // 读取凭证
        var url = repo.url
        if let credId = repo.credentialsId,
           let cred = try await Credential.find(credId, on: req.db) {
            url = CredentialApplier.applyToURL(url, credential: cred)
        }

        // 执行 git ls-remote --heads URL
        let proc = Process()
        proc.launchPath = "/usr/bin/env"
        proc.arguments = ["git", "ls-remote", "--heads", url]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        try proc.run()
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        // 解析 refs/heads/<branch>
        let branches = output.split(separator: "\n").compactMap { line -> String? in
            let parts = line.split(separator: "\t")
            guard parts.count == 2 else { return nil }
            let ref = parts[1]
            if ref.hasPrefix("refs/heads/") {
                return String(ref.dropFirst("refs/heads/".count))
            }
            return nil
        }
        return branches
    }
}