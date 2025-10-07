import Fluent

struct CreateIdempotencyKey: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("idempotency_keys")
            .id()
            .field("key", .string, .required)
            .field("method", .string, .required)
            .field("path", .string, .required)
            .field("request_hash", .string)
            .field("response_body", .string)
            .field("created_at", .datetime)
            .unique(on: "key", "method", "path")
            .create()
    }
    func revert(on database: any Database) async throws {
        try await database.schema("idempotency_keys").delete()
    }
}