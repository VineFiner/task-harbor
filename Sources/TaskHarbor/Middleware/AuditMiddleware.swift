import Vapor

// 简单访问审计中间件：记录方法、路径、请求IP与API Key 指纹（若存在）
// 默认仅写入日志；通过 FEATURE_AUDIT_ENABLED 控制是否启用
struct AuditMiddleware: Middleware {
    func respond(to request: Request, chainingTo next: any Responder) -> EventLoopFuture<Response> {
        let method = request.method.rawValue
        let path = request.url.path
        let ip = request.headers.forwarded.first?.for ?? request.remoteAddress?.ipAddress ?? "-"
        let apiKey = request.headers["X-API-Key"].first ?? "-"
        request.application.logger.info("[AUDIT] \(method) \(path) ip=\(ip) key=\(apiKey.isEmpty ? "-" : "****")")
        return next.respond(to: request)
    }
}