import Fluent
import Vapor

final class IdempotencyKey: Model, Content {
    static let schema = "idempotency_keys"

    @ID(key: .id)
    var id: UUID?

    @Field(key: "key")
    var key: String

    @Field(key: "method")
    var method: String

    @Field(key: "path")
    var path: String

    @OptionalField(key: "request_hash")
    var requestHash: String?

    @OptionalField(key: "response_body")
    var responseBody: String?

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    init() {}

    init(key: String, method: String, path: String, requestHash: String?, responseBody: String?) {
        self.key = key
        self.method = method
        self.path = path
        self.requestHash = requestHash
        self.responseBody = responseBody
    }
}

// Sendable 检查在 Swift 6 更严格；此模型仅用于 Fluent 的 DB 交互，使用 @unchecked 规避线程安全检查
extension IdempotencyKey: @unchecked Sendable {}