import Fluent
import Vapor

public final class WebhookConfig: Model, Content, @unchecked Sendable {
    public static let schema = "webhook_configs"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "provider")
    public var provider: String

    @Field(key: "secret")
    public var secret: String

    @Field(key: "repo_id")
    public var repoId: UUID

    public init() {}
    public init(id: UUID? = nil, provider: String, secret: String, repoId: UUID) {
        self.id = id
        self.provider = provider
        self.secret = secret
        self.repoId = repoId
    }
}