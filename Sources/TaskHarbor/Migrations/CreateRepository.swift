import Fluent

struct CreateRepository: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("repositories")
            .id()
            .field("name", .string, .required)
            .field("url", .string, .required)
            .field("default_workflow", .string)
            .field("credentials_id", .uuid)
            .create()
    }
    func revert(on database: any Database) async throws {
        try await database.schema("repositories").delete()
    }
}