import Foundation

// 基本事件模型（可按需扩展）；buildId 设为可选，便于渐进式接入
public enum BuildEvent {
    case buildStarted(buildId: UUID?, workflow: String)
    case jobStarted(buildId: UUID?, jobName: String)
    case stepStarted(buildId: UUID?, stepName: String, index: Int)
    case stepOutputLine(buildId: UUID?, stepIndex: Int, line: String, isError: Bool)
    case stepFinished(buildId: UUID?, stepName: String, index: Int, success: Bool, exitCode: Int32, errorMessage: String?)
    case jobFinished(buildId: UUID?, jobName: String, success: Bool)
    case buildFinished(buildId: UUID?, success: Bool, errorMessage: String?)
    case artifactsProduced(buildId: UUID?, stepIndex: Int, artifacts: [String])
}

// 事件总线协议
public protocol BuildEventBus: Sendable {
    func publish(_ event: BuildEvent)
    func subscribe(_ handler: @escaping (BuildEvent) -> Void)
}

// 默认实现：进程内订阅（线程安全尽量保持轻量）
public final class DefaultBuildEventBus: BuildEventBus {
    private let lock = NSLock()
    private var handlers: [(BuildEvent) -> Void] = []

    public init() {}

    public func publish(_ event: BuildEvent) {
        lock.lock()
        let hs = handlers
        lock.unlock()
        for h in hs { h(event) }
    }

    public func subscribe(_ handler: @escaping (BuildEvent) -> Void) {
        lock.lock()
        handlers.append(handler)
        lock.unlock()
    }
}

// 采用 @unchecked Sendable，配合 NSLock 保证线程安全，保持同步接口不变
extension DefaultBuildEventBus: @unchecked Sendable {}