import Vapor

struct BackgroundMaintenance: LifecycleHandler {
    let app: Application
    func willBoot(_ application: Application) throws {}
    func didBoot(_ application: Application) throws {
        // 每小时执行一次 GC
        Task.detached { [app] in
            while !Task.isCancelled {
                let retainDays = Int(ProcessInfo.processInfo.environment["ARTIFACT_RETENTION_DAYS"] ?? "") ?? 7
                let workRetain = Int(ProcessInfo.processInfo.environment["WORKSPACE_RETENTION_DAYS"] ?? "") ?? 14
                let quotaGB = Int(ProcessInfo.processInfo.environment["STORAGE_QUOTA_GB"] ?? "") ?? 50
                app.logger.debug("Maintenance: GC artifacts/workspaces start")
                app.artifactGC.gc(retainDays: retainDays, quotaGB: quotaGB)
                app.workspaces.cleanupExpired(retainDays: workRetain)
                app.logger.debug("Maintenance: GC done")
                try? await Task.sleep(nanoseconds: 3_600_000_000_000) // 1h
            }
        }
    }
    func shutdown(_ application: Application) {}
}
