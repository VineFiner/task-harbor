import Fluent
import Vapor

public enum CredentialType: String, Codable {
    case token
    case basic
    case ssh
}

public final class Credential: Model, Content, @unchecked Sendable {
    public static let schema = "credentials"

    @ID(key: .id)
    public var id: UUID?

    @Field(key: "type")
    public var type: String

    @OptionalField(key: "username")
    public var username: String?

    @OptionalField(key: "secret")
    public var secret: String?

    @OptionalField(key: "ssh_key_path")
    public var sshKeyPath: String?

    public init() {}
    public init(id: UUID? = nil, type: CredentialType, username: String? = nil, secret: String? = nil, sshKeyPath: String? = nil) {
        self.id = id
        self.type = type.rawValue
        self.username = username
        self.secret = secret
        self.sshKeyPath = sshKeyPath
    }
}