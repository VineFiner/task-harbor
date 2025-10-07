import Foundation
import Vapor

// 这些类型被存入 Application.Storage，需要满足 Sendable。
// 由于内部持有非 Sendable 引用（如 FileManager、NSRegularExpression、Application），采用 @unchecked Sendable。
// 注意：仅用于跨任务安全地引用实例，不在内部共享可变状态到并发上下文。
extension WorkspaceManager: @unchecked Sendable {}
extension ArtifactGCService: @unchecked Sendable {}
extension WebhookEventService: @unchecked Sendable {}
extension Redactor: @unchecked Sendable {}
extension BuildMetrics: @unchecked Sendable {}
extension FileSystemHealthService: @unchecked Sendable {}