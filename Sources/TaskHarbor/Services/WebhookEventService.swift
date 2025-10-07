import Vapor
import Fluent
import CryptoKit

final class WebhookEventService {
    func recordIfNew(provider: String, eventId: String, payload: ByteBuffer, db: any Database) async throws -> Bool {
        let hash = Self.sha256Hex(Data(buffer: payload))
        if let _ = try await WebhookEvent.query(on: db)
            .filter(\.$provider == provider)
            .filter(\.$eventId == eventId)
            .first() {
            return false
        }
        let evt = WebhookEvent(provider: provider, eventId: eventId, hash: hash)
        try await evt.save(on: db)
        return true
    }

    private static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}