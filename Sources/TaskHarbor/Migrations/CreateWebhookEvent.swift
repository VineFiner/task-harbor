import Fluent

struct CreateWebhookEvent: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("webhook_events")
            .id()
            .field("provider", .string, .required)
            .field("event_id", .string, .required)
            .field("hash", .string, .required)
            .field("received_at", .datetime)
            .unique(on: "provider", "event_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("webhook_events").delete()
    }
}