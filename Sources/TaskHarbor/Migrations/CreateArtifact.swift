import Fluent

struct CreateArtifact: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("artifacts")
            .id()
            .field("build_id", .uuid, .required, .references("builds", "id", onDelete: .cascade))
            .field("name", .string, .required)
            .field("path", .string, .required)
            .field("content_type", .string)
            .field("size", .int)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("artifacts").delete()
    }
}