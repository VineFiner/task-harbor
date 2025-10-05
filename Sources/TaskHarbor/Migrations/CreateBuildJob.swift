import Fluent

struct CreateBuildJob: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("build_jobs")
            .id()
            .field("build_id", .uuid, .required, .references("builds", "id", onDelete: .cascade))
            .field("key", .string, .required) // 对应 workflow jobs 字典的 key
            .field("name", .string)
            .field("status", .string, .required) // queued/running/success/failed/cancelled
            .field("started_at", .datetime)
            .field("completed_at", .datetime)
            .field("error_message", .string)
            .unique(on: "build_id", "key")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("build_jobs").delete()
    }
}