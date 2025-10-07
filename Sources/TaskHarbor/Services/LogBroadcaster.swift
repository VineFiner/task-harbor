import Foundation
import Vapor

// 实时日志广播：支持多订阅者（每个订阅者一个 AsyncStream）
actor LogBroadcaster {
    private struct Subscriber {
        let id: UUID
        let continuation: AsyncStream<String>.Continuation
    }
    private var subscribers: [UUID: [Subscriber]] = [:] // buildID -> subscribers
    // 可选指标：计数广播片段/完成次数
    private var metrics: BuildMetrics?

    func attach(metrics: BuildMetrics) {
        self.metrics = metrics
    }

    // 订阅指定 buildID 的日志流
    func subscribe(buildID: UUID) -> (id: UUID, stream: AsyncStream<String>) {
        let subId = UUID()
        var continuationRef: AsyncStream<String>.Continuation!
        let stream = AsyncStream<String>(String.self, bufferingPolicy: .unbounded) { cont in
            continuationRef = cont
        }
        let sub = Subscriber(id: subId, continuation: continuationRef)
        subscribers[buildID, default: []].append(sub)
        return (id: subId, stream: stream)
    }

    // 取消订阅
    func unsubscribe(buildID: UUID, id: UUID) {
        guard var list = subscribers[buildID] else { return }
        list.removeAll { $0.id == id }
        subscribers[buildID] = list.isEmpty ? nil : list
    }

    // 发布日志片段
    func publish(buildID: UUID, chunk: String) {
        guard let list = subscribers[buildID], !list.isEmpty else { return }
        for s in list {
            s.continuation.yield(chunk)
        }
        metrics?.inc("log_broadcast_chunks_total")
    }

    // 完成一个 build 的所有订阅（可在构建结束时调用）
    func finish(buildID: UUID) {
        guard let list = subscribers.removeValue(forKey: buildID) else { return }
        for s in list {
            s.continuation.finish()
        }
        metrics?.inc("log_broadcast_finishes_total")
    }
}

// Application 存储拓展
extension Application {
    private struct LogBroadcasterKey: StorageKey { typealias Value = LogBroadcaster }
    var logBroadcaster: LogBroadcaster {
        get {
            guard let v = storage[LogBroadcasterKey.self] else {
                fatalError("LogBroadcaster not configured. Set app.logBroadcaster in configure(_:)")
            }
            return v
        }
        set { storage[LogBroadcasterKey.self] = newValue }
    }
}