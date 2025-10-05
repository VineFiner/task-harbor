import Vapor

struct APISecurityMiddleware: AsyncMiddleware {
    private let requireKey: Bool
    private let apiKey: String?
    private let rateLimiter: RateLimiter

    init(apiKey: String?, rateLimiter: RateLimiter) {
        self.apiKey = apiKey
        self.requireKey = !(apiKey?.isEmpty ?? true)
        self.rateLimiter = rateLimiter
    }

    private func clientIP(from request: Request) -> String {
        if let xff = request.headers.first(name: "X-Forwarded-For")?.split(separator: ",").first {
            let ip = xff.trimmingCharacters(in: .whitespaces)
            if !ip.isEmpty { return ip }
        }
        return request.remoteAddress?.ipAddress ?? request.remoteAddress?.hostname ?? "unknown"
    }

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        // 仅拦截 /api/ 前缀
        let path = request.url.path
        guard path.hasPrefix("/api/") else {
            return try await next.respond(to: request)
        }

        // 限流（按 IP 或代理头）
        let ip = clientIP(from: request)
        let allowed = await rateLimiter.allow(key: "ip:\(ip)")
        if !allowed {
            await request.application.metrics.inc("rate_limited_total")
            throw Abort(.tooManyRequests, reason: "rate limit exceeded")
        }

        // API Key 校验（仅当配置了 API_KEY）
        if requireKey {
            let key = request.headers.first(name: "X-API-Key")
            if key == nil || key != apiKey {
                throw Abort(.unauthorized, reason: "invalid API key")
            }
        }

        return try await next.respond(to: request)
    }
}