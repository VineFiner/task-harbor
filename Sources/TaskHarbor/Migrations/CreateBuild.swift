import Fluent

struct CreateBuild: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("builds")
            .id()
            .field("repository", .string, .required)
            .field("branch", .string, .required)
            .field("commit", .string, .required)
            .field("workflow_name", .string, .required)
            .field("status", .string, .required)
            .field("environment", .json)
            .field("profile", .string)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .field("started_at", .datetime)
            .field("completed_at", .datetime)
            .field("error_message", .string)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("builds").delete()
    }
}