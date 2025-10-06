import Foundation
import Logging
import Subprocess
#if canImport(System)
import System
#else
import SystemPackage
#endif

public actor SubprocessManager {
    private let logger: Logger
    private let defaultTimeout: TimeInterval
    private var stopped = false

    public init(logger: Logger, defaultTimeout: TimeInterval = 3600) {
        self.logger = logger
        self.defaultTimeout = defaultTimeout
    }

    public func stop() {
        stopped = true
        logger.info("SubprocessManager stopped")
    }

    // 将 URL? 转换为 FilePath?
    private func filePath(from url: URL?) -> FilePath? {
        guard let url else { return nil }
        return FilePath(url.path)
    }

    // 把 [String:String] 覆盖应用到继承环境
    private func inheritEnvironment(with overrides: [String: String]) -> Subprocess.Environment {
        // 使用 inherit.updating：nil 表示删除，非 nil 表示覆盖
        var updates: [Subprocess.Environment.Key: String?] = [:]
        for (k, v) in overrides {
            if let key = Subprocess.Environment.Key(rawValue: k) {
                updates[key] = v
            }
        }
        return .inherit.updating(updates)
    }

    // 流式执行：逐段回调输出，同时返回最终结果
    public func executeShellStreaming(_ command: String,
                                      in directory: URL? = nil,
                                      env: [String: String] = [:],
                                      timeout: TimeInterval? = nil,
                                      onStdout: ((String) -> Void)? = nil,
                                      onStderr: ((String) -> Void)? = nil) async throws -> SubprocessResult {
        logger.info("Execute shell(stream): \(command)")
        if stopped {
            return SubprocessResult(exitCode: 130, standardOutput: "", standardError: "SubprocessManager stopped")
        }

        // 注意：官方库当前不内置超时参数，这里先不实现超时强杀，后续可在外层用 Task.timeout 或取消来处理
        // 有需要可结合 Task.sleep + cancel + 发送信号扩展
        let workingDir = filePath(from: directory)
        let environment = inheritEnvironment(with: env)

        // /bin/bash -lc "command"
        let config = Subprocess.Configuration(
            executable: .path(FilePath("/bin/bash")),
            arguments: ["-lc", command],
            environment: environment,
            workingDirectory: workingDir
        )

        var stdoutAgg = ""
        var stderrAgg = ""
        do {
            let execResult = try await Subprocess.run(
                config,
                preferredBufferSize: nil
            ) { execution, stdinWriter, stdoutSeq, stderrSeq in
                // 使用 AsyncStream 汇聚两路输出，避免在并发子任务中直接调用回调导致的发送隔离问题
                let stream = AsyncStream<(Int, String)> { continuation in
                    // 启动异步任务并发消费 stdout/stderr 序列
                    Task {
                        do {
                            try await withThrowingTaskGroup(of: Void.self) { group in
                                group.addTask {
                                    for try await line in stdoutSeq.lines(encoding: UTF8.self) {
                                        continuation.yield((0, line + "\n"))
                                    }
                                }
                                group.addTask {
                                    for try await line in stderrSeq.lines(encoding: UTF8.self) {
                                        continuation.yield((1, line + "\n"))
                                    }
                                }
                                try await group.waitForAll()
                            }
                        } catch {
                            // 将错误以 stderr 形式抛到流里，便于错误可视
                            continuation.yield((1, "Subprocess streaming error: \\(error)\\n"))
                        }
                        continuation.finish()
                    }
                }
                for await (kind, s) in stream {
                    if kind == 0 {
                        stdoutAgg += s
                        onStdout?(s)
                    } else {
                        stderrAgg += s
                        onStderr?(s)
                    }
                }
                // body 返回任意值，这里不需要返回内容
                return ()
            }

            // 解析退出码
            let code: Int32 = {
                switch execResult.terminationStatus {
                case .exited(let c): return Int32(c)
                case .unhandledException(let sig):
                    // 将异常信号映射为非零退出码（通用做法 128+信号）
                    return Int32(128 + sig)
                }
            }()

            return SubprocessResult(exitCode: code, standardOutput: stdoutAgg, standardError: stderrAgg)
        } catch {
            return SubprocessResult(
                exitCode: 1,
                standardOutput: stdoutAgg,
                standardError: stderrAgg.isEmpty ? "Subprocess error: \(error)" : stderrAgg + "\n\(error)"
            )
        }
    }

    // 一次性收集版本：使用 CollectedResult
    public func executeShell(_ command: String,
                             in directory: URL? = nil,
                             env: [String: String] = [:],
                             timeout: TimeInterval? = nil) async throws -> SubprocessResult {
        if stopped {
            return SubprocessResult(exitCode: 130, standardOutput: "", standardError: "SubprocessManager stopped")
        }
        let workingDir = filePath(from: directory)
        let environment = inheritEnvironment(with: env)

        let config = Subprocess.Configuration(
            executable: .path(FilePath("/bin/bash")),
            arguments: ["-lc", command],
            environment: environment,
            workingDirectory: workingDir
        )

        do {
            // 采用字符串收集器（默认 Output/ Error 协议实现为 String）
            // 通过 API.swift 可知需要提供 OutputProtocol & ErrorOutputProtocol，默认有 .stringCollector()
            // 为避免猜测具体构造器，这里改用“自定义运行 + 序列抓取”与流式一致，但不回调
            var stdout = ""
            var stderr = ""
            let execResult = try await Subprocess.run(
                config,
                preferredBufferSize: nil
            ) { execution, stdinWriter, stdoutSeq, stderrSeq in
                try await withThrowingTaskGroup(of: (Int, String).self) { group in
                    group.addTask { () -> (Int, String) in
                        var local = ""
                        for try await line in stdoutSeq.lines(encoding: UTF8.self) {
                            local += line + "\n"
                        }
                        return (0, local)
                    }
                    group.addTask { () -> (Int, String) in
                        var local = ""
                        for try await line in stderrSeq.lines(encoding: UTF8.self) {
                            local += line + "\n"
                        }
                        return (1, local)
                    }
                    var outCollected = ""
                    var errCollected = ""
                    for try await (kind, payload) in group {
                        if kind == 0 { outCollected += payload } else { errCollected += payload }
                    }
                    stdout += outCollected
                    stderr += errCollected
                }
                return ()
            }

            let code: Int32 = {
                switch execResult.terminationStatus {
                case .exited(let c): return Int32(c)
                case .unhandledException(let sig): return Int32(128 + sig)
                }
            }()

            return SubprocessResult(exitCode: code, standardOutput: stdout, standardError: stderr)
        } catch {
            return SubprocessResult(exitCode: 1, standardOutput: "", standardError: "Subprocess error: \(error)")
        }
    }
}

public struct SubprocessResult: Sendable {
    public let exitCode: Int32
    public let standardOutput: String
    public let standardError: String

    public init(exitCode: Int32, standardOutput: String, standardError: String) {
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
    }
}