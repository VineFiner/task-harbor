import Fluent
import Vapor

public final class Build: Model, Content, @unchecked Sendable {
    public static let schema = "builds"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "repository")
    public var repository: String

    @Field(key: "branch")
    public var branch: String

    @Field(key: "commit")
    public var commit: String

    @Field(key: "workflow_name")
    public var workflowName: String

    @Field(key: "status")
    public var status: String

    @OptionalField(key: "environment")
    public var environment: [String: String]?

    @OptionalField(key: "profile")
    public var profile: String?

    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    public var updatedAt: Date?

    @OptionalField(key: "started_at")
    public var startedAt: Date?

    @OptionalField(key: "completed_at")
    public var completedAt: Date?

    @OptionalField(key: "error_message")
    public var errorMessage: String?

    public init() {}

    public init(id: UUID? = nil,
                repository: String,
                branch: String,
                commit: String,
                workflowName: String,
                status: String,
                environment: [String: String]? = nil,
                profile: String? = nil) {
        self.id = id
        self.repository = repository
        self.branch = branch
        self.commit = commit
        self.workflowName = workflowName
        self.status = status
        self.environment = environment
        self.profile = profile
    }
}

