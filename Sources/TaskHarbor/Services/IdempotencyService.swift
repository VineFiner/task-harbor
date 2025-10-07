import Vapor
import Fluent

// 幂等服务骨架：默认不启用；启用后可由特定路由调用，或接入中间件
struct IdempotencyService {
    let db: any Database

    func find(key: String, method: String, path: String, requestHash: String?) async throws -> IdempotencyKey? {
        try await IdempotencyKey.query(on: db)
            .filter(\.$key == key)
            .filter(\.$method == method)
            .filter(\.$path == path)
            .first()
    }

    func store(key: String, method: String, path: String, requestHash: String?, responseBody: String?) async throws {
        let m = IdempotencyKey(key: key, method: method, path: path, requestHash: requestHash, responseBody: responseBody)
        try await m.save(on: db)
    }
}