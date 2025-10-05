import Vapor
import Fluent
import TaskHarborCore

final class BuildStep: Model, Content, @unchecked Sendable {
    static let schema = "build_steps"

    @ID(key: .id)
    var id: UUID?

    @Parent(key: "job_id")
    var job: BuildJob

    @Field(key: "index")
    var index: Int

    @Field(key: "name")
    var name: String?

    @Field(key: "run")
    var run: String?

    @Field(key: "uses")
    var uses: String?

    @Field(key: "status")
    var status: String

    @Timestamp(key: "started_at", on: .none)
    var startedAt: Date?

    @Timestamp(key: "completed_at", on: .none)
    var completedAt: Date?

    @OptionalField(key: "exit_code")
    var exitCode: Int?

    @OptionalField(key: "error_message")
    var errorMessage: String?

    init() {}

    init(id: UUID? = nil, jobID: UUID, index: Int, name: String?, run: String?, uses: String?, status: String) {
        self.id = id
        self.$job.id = jobID
        self.index = index
        self.name = name
        self.run = run
        self.uses = uses
        self.status = status
    }
}
