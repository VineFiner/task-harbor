import Fluent
import Vapor

public final class Repository: Model, Content, @unchecked Sendable {
    public static let schema = "repositories"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "name")
    public var name: String

    @Field(key: "url")
    public var url: String

    @OptionalField(key: "default_workflow")
    public var defaultWorkflow: String?

    @OptionalField(key: "credentials_id")
    public var credentialsId: UUID?

    public init() {}

    public init(id: UUID? = nil, name: String, url: String, defaultWorkflow: String? = nil, credentialsId: UUID? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.defaultWorkflow = defaultWorkflow
        self.credentialsId = credentialsId
    }
}