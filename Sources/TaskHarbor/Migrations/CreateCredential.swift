import Fluent

struct CreateCredential: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("credentials")
            .id()
            .field("type", .string, .required)
            .field("username", .string)
            .field("secret", .string)
            .field("ssh_key_path", .string)
            .create()
    }
    func revert(on database: any Database) async throws {
        try await database.schema("credentials").delete()
    }
}