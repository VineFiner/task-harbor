import Fluent

struct CreateWebhookConfig: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("webhook_configs")
            .id()
            .field("provider", .string, .required)
            .field("secret", .string, .required)
            .field("repo_id", .uuid, .required)
            .create()
    }
    func revert(on database: any Database) async throws {
        try await database.schema("webhook_configs").delete()
    }
}