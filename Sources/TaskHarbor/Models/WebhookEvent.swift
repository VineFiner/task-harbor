import Fluent
import Vapor

final class WebhookEvent: Model, Content,@unchecked Sendable {
    static let schema = "webhook_events"

    @ID(key: .id)
    var id: UUID?

    @Field(key: "provider")
    var provider: String

    @Field(key: "event_id")
    var eventId: String

    @Field(key: "hash")
    var hash: String

    @Timestamp(key: "received_at", on: .create)
    var receivedAt: Date?

    init() {}


    init(provider: String, eventId: String, hash: String) {
        self.provider = provider
        self.eventId = eventId
        self.hash = hash
    }
}
