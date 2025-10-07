import Vapor

extension Application {
    private struct WorkspaceKey: StorageKey { typealias Value = WorkspaceManager }
    private struct ArtifactGCKey: StorageKey { typealias Value = ArtifactGCService }
    private struct WebhookEventKey: StorageKey { typealias Value = WebhookEventService }
    private struct RedactorKey: StorageKey { typealias Value = Redactor }
    private struct MetricsKey: StorageKey { typealias Value = BuildMetrics }
    private struct FSHealthKey: StorageKey { typealias Value = FileSystemHealthService }

    var workspaces: WorkspaceManager {
        get { storage[WorkspaceKey.self]! }
        set { storage[WorkspaceKey.self] = newValue }
    }
    var artifactGC: ArtifactGCService {
        get { storage[ArtifactGCKey.self]! }
        set { storage[ArtifactGCKey.self] = newValue }
    }
    var webhookEvents: WebhookEventService {
        get { storage[WebhookEventKey.self]! }
        set { storage[WebhookEventKey.self] = newValue }
    }
    var redactor: Redactor {
        get { storage[RedactorKey.self]! }
        set { storage[RedactorKey.self] = newValue }
    }
    var bhMetrics: BuildMetrics {
        get { storage[MetricsKey.self]! }
        set { storage[MetricsKey.self] = newValue }
    }
    var fsHealth: FileSystemHealthService {
        get { storage[FSHealthKey.self]! }
        set { storage[FSHealthKey.self] = newValue }
    }
}
