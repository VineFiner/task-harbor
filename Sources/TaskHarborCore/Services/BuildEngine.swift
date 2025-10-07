import Foundation
import Logging

public struct ProducedArtifact: Sendable {
    public let path: String
    public let name: String?
    public let contentType: String?
    public init(path: String, name: String? = nil, contentType: String? = nil) {
        self.path = path
        self.name = name
        self.contentType = contentType
    }
}

public protocol BuildEventReporter: Sendable {
    func jobStarted(key: String, name: String?)
    func jobFinished(key: String, name: String?, success: Bool, errorMessage: String?)
    func stepStarted(jobKey: String, index: Int, name: String?, run: String?)
    func stepOutput(jobKey: String, index: Int, stdout: String, stderr: String)
    func stepFinished(jobKey: String, index: Int, success: Bool, exitCode: Int32, errorMessage: String?)
    func stepArtifacts(jobKey: String, index: Int, artifacts: [ProducedArtifact])
}

public struct BuildEngine: Sendable {
    public let logger: Logger
    public let subprocess: SubprocessManager
    // 可插拔的日志与制品/状态回调（最佳实践，默认不注入以保持现有行为）
    public let logSink: (any LogSink)?
    public let artifactSink: (any ArtifactSink)?
    public let statusSink: (any StatusSink)?
    // 可选事件总线：存在时发布生命周期事件（默认不注入，行为不变）
    public let eventBus: (any BuildEventBus)?

    public init(logger: Logger,
                subprocess: SubprocessManager,
                logSink: (any LogSink)? = nil,
                artifactSink: (any ArtifactSink)? = nil,
                statusSink: (any StatusSink)? = nil,
                eventBus: (any BuildEventBus)? = nil) {
        self.logger = logger
        self.subprocess = subprocess
        self.logSink = logSink
        self.artifactSink = artifactSink
        self.statusSink = statusSink
        self.eventBus = eventBus
    }

    // 运行工作流：基于 needs 分批并行执行，同批内并行，任一失败则短路
    public func run(spec: WorkflowSpec,
                    baseEnv: [String: String] = [:],
                    workingDirectory: URL? = nil,
                    reporter: (any BuildEventReporter)? = nil) async -> (Bool, String?) {
        var finished: Set<String> = []
        var pending = Dictionary(uniqueKeysWithValues: spec.jobs.map { ($0.key, $0.value) })

        while !pending.isEmpty {
            // 选出一批可执行的作业：needs 全部在 finished 中或为空
            let ready = pending.keys.filter { key in
                guard let job = pending[key] else { return false }
                if let needs = job.needs { return needs.allSatisfy { finished.contains($0) } }
                return true
            }
            if ready.isEmpty {
                let msg = "Cyclic or unsatisfied dependencies among jobs: \(Array(pending.keys))"
                logger.error("\(msg)")
                return (false, msg)
            }

            // 同批并行执行
            var batchFailed = false
            var batchError: String?
            await withTaskGroup(of: (String, Bool, String?).self) { group in
                for jobKey in ready {
                    guard let job = pending[jobKey] else { continue }
                    let jobEnv = mergeEnv(baseEnv, job.env)
                    eventBus?.publish(.jobStarted(buildId: nil, jobName: job.name ?? jobKey))
                    reporter?.jobStarted(key: jobKey, name: job.name)
                    statusSink?.jobStarted(key: jobKey, name: job.name)
                    group.addTask {
                        let okErr = await self.runJob(jobKey: jobKey,
                                                      job: job,
                                                      env: jobEnv,
                                                      workingDirectory: workingDirectory,
                                                      reporter: reporter)
                        return (jobKey, okErr.0, okErr.1)
                    }
                }
                for await (jobKey, ok, err) in group {
                    if !ok {
                        batchFailed = true
                        batchError = err
                    }
                    eventBus?.publish(.jobFinished(buildId: nil, jobName: pending[jobKey]?.name ?? jobKey, success: ok))
                    reporter?.jobFinished(key: jobKey, name: pending[jobKey]?.name, success: ok, errorMessage: err)
                    statusSink?.jobFinished(key: jobKey, name: pending[jobKey]?.name, success: ok, errorMessage: err)
                }
            }
            // 从 pending 移除已尝试的 ready
            for jobKey in ready { pending.removeValue(forKey: jobKey) }

            if batchFailed {
                return (false, batchError ?? "Unknown job failure")
            } else {
                for jobKey in ready { finished.insert(jobKey) }
            }
        }

        return (true, nil)
    }

    private func runJob(jobKey: String,
                        job: WorkflowSpec.Job,
                        env: [String:String],
                        workingDirectory: URL?,
                        reporter: (any BuildEventReporter)?) async -> (Bool, String?) {
        // 步骤顺序执行
        for (idx, step) in job.steps.enumerated() {
            if let run = step.run?.trimmingCharacters(in: .whitespacesAndNewlines), !run.isEmpty {
                let stepEnv = mergeEnv(env, step.env)
                let stepName = step.name ?? String(run.prefix(40))
                eventBus?.publish(.stepStarted(buildId: nil, stepName: stepName, index: idx))
                reporter?.stepStarted(jobKey: jobKey, index: idx, name: stepName, run: run)
                statusSink?.stepStarted(jobKey: jobKey, index: idx, name: stepName, run: run)
                logger.info("Run step: \(stepName) in job \(jobKey)")
                do {
                    let result = try await subprocess.executeShellStreaming(
                        run,
                        in: workingDirectory,
                        env: stepEnv,
                        timeout: step.timeoutSeconds.map { TimeInterval($0) },
                        onStdout: { chunk in
                            if !chunk.isEmpty {
                                reporter?.stepOutput(jobKey: jobKey, index: idx, stdout: chunk, stderr: "")
                                logSink?.stepOutput(jobKey: jobKey, index: idx, stdout: chunk, stderr: "")
                            }
                        },
                        onStderr: { chunk in
                            if !chunk.isEmpty {
                                reporter?.stepOutput(jobKey: jobKey, index: idx, stdout: "", stderr: chunk)
                                logSink?.stepOutput(jobKey: jobKey, index: idx, stdout: "", stderr: chunk)
                            }
                        }
                    )
                    if result.exitCode != 0 {
                        let msg = "Step failed (job=\(jobKey)): exit=\(result.exitCode) stderr=\(result.standardError)"
                        logger.error("\(msg)")
                        eventBus?.publish(.stepFinished(buildId: nil, stepName: stepName, index: idx, success: false, exitCode: result.exitCode, errorMessage: msg))
                        reporter?.stepFinished(jobKey: jobKey, index: idx, success: false, exitCode: result.exitCode, errorMessage: msg)
                        statusSink?.stepFinished(jobKey: jobKey, index: idx, success: false, exitCode: result.exitCode, errorMessage: msg)
                        return (false, msg)
                    }
                    eventBus?.publish(.stepFinished(buildId: nil, stepName: stepName, index: idx, success: true, exitCode: result.exitCode, errorMessage: nil))
                    reporter?.stepFinished(jobKey: jobKey, index: idx, success: true, exitCode: result.exitCode, errorMessage: nil)
                    statusSink?.stepFinished(jobKey: jobKey, index: idx, success: true, exitCode: result.exitCode, errorMessage: nil)
                    if let arts = step.artifacts, !arts.isEmpty {
                        let produced: [ProducedArtifact] = arts.map { a in
                            let raw = a.path
                            let abs: String
                            if raw.hasPrefix("/") {
                                abs = raw
                            } else if let wd = workingDirectory {
                                abs = wd.appendingPathComponent(raw).path
                            } else {
                                abs = raw
                            }
                            return ProducedArtifact(
                                path: abs,
                                name: a.name ?? URL(fileURLWithPath: abs).lastPathComponent,
                                contentType: a.contentType
                            )
                        }
                        eventBus?.publish(.artifactsProduced(buildId: nil, stepIndex: idx, artifacts: produced.map { $0.path }))
                        reporter?.stepArtifacts(jobKey: jobKey, index: idx, artifacts: produced)
                        artifactSink?.stepArtifacts(jobKey: jobKey, index: idx, artifacts: produced)
                    }
                } catch {
                    let msg = "Subprocess error in job \(jobKey): \(error.localizedDescription)"
                    logger.error("\(msg)")
                    eventBus?.publish(.stepFinished(buildId: nil, stepName: stepName, index: idx, success: false, exitCode: -1, errorMessage: msg))
                    reporter?.stepFinished(jobKey: jobKey, index: idx, success: false, exitCode: -1, errorMessage: msg)
                    statusSink?.stepFinished(jobKey: jobKey, index: idx, success: false, exitCode: -1, errorMessage: msg)
                    return (false, msg)
                }
            } else if let uses = step.uses {
                let msg = "uses not supported yet: \(uses)"
                logger.error("\(msg)")
                eventBus?.publish(.stepFinished(buildId: nil, stepName: step.name ?? String((step.run ?? "").prefix(40)), index: idx, success: false, exitCode: -1, errorMessage: msg))
                reporter?.stepFinished(jobKey: jobKey, index: idx, success: false, exitCode: -1, errorMessage: msg)
                statusSink?.stepFinished(jobKey: jobKey, index: idx, success: false, exitCode: -1, errorMessage: msg)
                return (false, msg)
            } else {
                continue
            }
        }
        return (true, nil)
    }

    // 合并环境：后者覆盖前者
    private func mergeEnv(_ a: [String:String], _ b: [String:String]?) -> [String:String] {
        var merged = a
        if let b = b {
            for (k, v) in b { merged[k] = v }
        }
        return merged
    }
}
