import Fluent

struct CreateBuildStep: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("build_steps")
            .id()
            .field("job_id", .uuid, .required, .references("build_jobs", "id", onDelete: .cascade))
            .field("index", .int, .required) // 步骤顺序
            .field("name", .string)
            .field("run", .string)
            .field("uses", .string)
            .field("status", .string, .required) // queued/running/success/failed/cancelled
            .field("started_at", .datetime)
            .field("completed_at", .datetime)
            .field("exit_code", .int)
            .field("error_message", .string)
            .unique(on: "job_id", "index")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("build_steps").delete()
    }
}