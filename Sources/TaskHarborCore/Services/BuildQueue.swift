import Foundation

public struct BuildRequest: Sendable {
    public let id: UUID
    public let repository: String
    public let branch: String
    public let commit: String

    public init(id: UUID, repository: String, branch: String, commit: String) {
        self.id = id
        self.repository = repository
        self.branch = branch
        self.commit = commit
    }
}

public struct BuildResult: Sendable {
    public let id: UUID
    public let success: Bool

    public init(id: UUID, success: Bool) {
        self.id = id
        self.success = success
    }
}

// 队列对外暴露的状态
public enum QueueState: String, Sendable {
    case queued
    case running
    case success
    case failed
    case cancelled
}

public actor BuildQueue {
    public typealias Runner = (BuildRequest) async -> BuildResult

    private var waiting: [BuildRequest] = []
    private var stopping = false
    private var running: [UUID: Task<BuildResult, Never>] = [:]
    private var state: [UUID: QueueState] = [:]
    private var startedAt: [UUID: Date] = [:]
    private var completedAt: [UUID: Date] = [:]
    // 新增：排队开始时间，用于计算等待时长
    private var enqueuedAt: [UUID: Date] = [:]
    // 可选指标回调：等待时长直方图（秒）
    private let onWaitSeconds: ((TimeInterval) -> Void)?

    private let maxConcurrent: Int
    private let runner: Runner

    public init(maxConcurrentBuilds: Int = 3,
                onWaitSeconds: ((TimeInterval) -> Void)? = nil,
                runner: @escaping Runner = { req in
        // 默认runner：直接成功
        return BuildResult(id: req.id, success: true)
    }) {
        self.maxConcurrent = maxConcurrentBuilds
        self.onWaitSeconds = onWaitSeconds
        self.runner = runner
    }

    @discardableResult
    public func enqueue(_ request: BuildRequest) async -> UUID {
        guard !stopping else { return request.id }
        waiting.append(request)
        state[request.id] = .queued
        enqueuedAt[request.id] = Date()
        await process()
        return request.id
    }

    public func cancel(_ id: UUID) async {
        waiting.removeAll { $0.id == id }
        if let task = running[id] {
            task.cancel()
            running.removeValue(forKey: id)
        }
        state[id] = .cancelled
        completedAt[id] = Date()
    }

    public func status(of id: UUID) async -> (state: QueueState?, startedAt: Date?, completedAt: Date?) {
        return (state[id], startedAt[id], completedAt[id])
    }

    // 返回队列中的位置（1-based）。若已运行或完成，返回 0；若未找到，返回 nil。
    public func position(of id: UUID) async -> Int? {
        if let s = state[id] {
            switch s {
            case .queued:
                if let idx = waiting.firstIndex(where: { $0.id == id }) {
                    return idx + 1
                } else {
                    // 已经在queued但不在waiting，可能即将被取出，视为第1位
                    return 1
                }
            case .running, .success, .failed, .cancelled:
                return 0
            }
        }
        return nil
    }

    private func process() async {
        while !stopping && running.count < maxConcurrent && !waiting.isEmpty {
            let req = waiting.removeFirst()
            state[req.id] = .running
            startedAt[req.id] = Date()
            if let t0 = enqueuedAt.removeValue(forKey: req.id) {
                let wait = Date().timeIntervalSince(t0)
                onWaitSeconds?(wait)
            }

            let t = Task { () -> BuildResult in
                let result = await runner(req)
                return result
            }

            running[req.id] = t

            Task {
                let result = await t.value
                self.finish(id: result.id, success: result.success)
                // 继续触发下一批
                await self.process()
            }
        }
    }

    private func finish(id: UUID, success: Bool) {
        running.removeValue(forKey: id)
        state[id] = success ? .success : .failed
        completedAt[id] = Date()
    }

    public func shutdown() async {
        stopping = true
        // 取消所有运行中的任务
        for (_, task) in running {
            task.cancel()
        }
        running.removeAll()
        // 将所有等待任务标记为取消
        for req in waiting {
            state[req.id] = .cancelled
            completedAt[req.id] = Date()
        }
        waiting.removeAll()
    }
}
