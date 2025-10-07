import Vapor
import Fluent

struct QueueRebuilder: LifecycleHandler {
    let app: Application
    func willBoot(_ application: Application) throws {}
    func didBoot(_ application: Application) throws {
        Task.detached { [app] in
            // Build/BuildStatus 不可用时降级：仅记录日志，保留扩展点
            app.logger.debug("QueueRebuilder: skipped (Build model unavailable)")
        }
    }
    func shutdown(_ application: Application) {}
}
