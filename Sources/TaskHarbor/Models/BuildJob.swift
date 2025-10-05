import Vapor
import Fluent
import TaskHarborCore

final class BuildJob: Model, Content, @unchecked Sendable {
    static let schema = "build_jobs"

    @ID(key: .id)
    var id: UUID?

    @Parent(key: "build_id")
    var build: Build

    @Field(key: "key")
    var key: String

    @Field(key: "name")
    var name: String?

    @Field(key: "status")
    var status: String

    @Timestamp(key: "started_at", on: .none)
    var startedAt: Date?

    @Timestamp(key: "completed_at", on: .none)
    var completedAt: Date?

    @OptionalField(key: "error_message")
    var errorMessage: String?

    @Children(for: \.$job)
    var steps: [BuildStep]

    init() {}

    init(id: UUID? = nil, buildID: UUID, key: String, name: String?, status: String) {
        self.id = id
        self.$build.id = buildID
        self.key = key
        self.name = name
        self.status = status
    }
}
