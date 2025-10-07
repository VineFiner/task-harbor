import Vapor

final class BuildMetrics {
    private let app: Application
    init(app: Application) { self.app = app }

    func inc(_ name: String) {
        let app = self.app
        Task.detached { await app.metrics.inc(name) }
    }

    func observeSeconds(_ name: String, value: TimeInterval) {
        let app = self.app
        Task.detached { await app.metrics.observeSeconds(name, value: value) }
    }
}