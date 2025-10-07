import Foundation
import Vapor
import TaskHarborCore
import Fluent

final class BuildDBReporter: BuildEventReporter {
    private let app: Application
    private let buildId: UUID

    init(app: Application, buildId: UUID) {
        self.app = app
        self.buildId = buildId
    }

    func jobStarted(key: String, name: String?) {
        Task {
            do {
                let job = try await ensureJob(key: key, name: name)
                job.status = BuildStatus.running.rawValue
                job.startedAt = Date()
                try await job.save(on: app.db)
            } catch {
                app.logger.error("jobStarted persist error: \(error.localizedDescription)")
            }
        }
    }

    func jobFinished(key: String, name: String?, success: Bool, errorMessage: String?) {
        Task {
            do {
                let job = try await ensureJob(key: key, name: name)
                job.status = success ? BuildStatus.success.rawValue : BuildStatus.failed.rawValue
                job.completedAt = Date()
                job.errorMessage = errorMessage
                try await job.save(on: app.db)
            } catch {
                app.logger.error("jobFinished persist error: \(error.localizedDescription)")
            }
        }
    }

    func stepStarted(jobKey: String, index: Int, name: String?, run: String?) {
        Task {
            do {
                let job = try await ensureJob(key: jobKey, name: nil)
                let step = try await ensureStep(jobId: job.requireID(), index: index, name: name, run: run)
                step.status = BuildStatus.running.rawValue
                step.startedAt = Date()
                try await step.save(on: app.db)
            } catch {
                app.logger.error("stepStarted persist error: \(error.localizedDescription)")
            }
        }
    }

    func stepOutput(jobKey: String, index: Int, stdout: String, stderr: String) {
        // 写入聚合日志 + 实时广播
        Task {
            do {
                let redact = app.redactor
                if !stdout.isEmpty {
                    let out = redact.redact(stdout)
                    try await app.logFiles.append(buildID: buildId, text: out)
                    await app.logBroadcaster.publish(buildID: buildId, chunk: out)
                }
                if !stderr.isEmpty {
                    let err = redact.redact(stderr)
                    try await app.logFiles.append(buildID: buildId, text: err)
                    await app.logBroadcaster.publish(buildID: buildId, chunk: err)
                }
            } catch {
                app.logger.error("append/broadcast log error: \(error.localizedDescription)")
            }
        }
    }

    func stepFinished(jobKey: String, index: Int, success: Bool, exitCode: Int32, errorMessage: String?) {
        Task {
            do {
                let job = try await ensureJob(key: jobKey, name: nil)
                let step = try await ensureStep(jobId: job.requireID(), index: index, name: nil, run: nil)
                step.status = success ? BuildStatus.success.rawValue : BuildStatus.failed.rawValue
                step.completedAt = Date()
                step.exitCode = Int(exitCode)
                step.errorMessage = errorMessage
                try await step.save(on: app.db)
            } catch {
                app.logger.error("stepFinished persist error: \(error.localizedDescription)")
            }
        }
    }

    // 采集并登记步骤产物（由引擎在步骤成功后触发）
    func stepArtifacts(jobKey: String, index: Int, artifacts: [ProducedArtifact]) {
        Task {
            do {
                let job = try await ensureJob(key: jobKey, name: nil)
                _ = try job.requireID()
                let workdir = app.directory.workingDirectory
                let destDir = URL(fileURLWithPath: workdir)
                    .appendingPathComponent("data", isDirectory: true)
                    .appendingPathComponent("artifacts", isDirectory: true)
                    .appendingPathComponent(buildId.uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

                for art in artifacts {
                    let srcURL = URL(fileURLWithPath: art.path)
                    guard FileManager.default.fileExists(atPath: srcURL.path) else {
                        app.logger.warning("artifact not found: \(srcURL.path)")
                        continue
                    }
                    let filename = art.name ?? srcURL.lastPathComponent
                    var dstURL = destDir.appendingPathComponent(filename, isDirectory: false)

                    // 若目标重名，添加序号后缀避免覆盖
                    if FileManager.default.fileExists(atPath: dstURL.path) {
                        let baseName = dstURL.deletingPathExtension().lastPathComponent
                        let ext = dstURL.pathExtension.isEmpty ? "" : ".\(dstURL.pathExtension)"
                        var i = 1
                        while true {
                            let candidate = destDir.appendingPathComponent("\(baseName).\(i)\(ext)")
                            if !FileManager.default.fileExists(atPath: candidate.path) {
                                dstURL = candidate
                                break
                            }
                            i += 1
                        }
                    }

                    do {
                        // 复制文件到 artifacts 目录
                        if FileManager.default.fileExists(atPath: dstURL.path) {
                            try FileManager.default.removeItem(at: dstURL)
                        }
                        try FileManager.default.copyItem(at: srcURL, to: dstURL)
                    } catch {
                        app.logger.error("copy artifact failed: src=\(srcURL.path) dst=\(dstURL.path) err=\(error.localizedDescription)")
                        continue
                    }

                    // 登记入库
                    let dataSize = (try? Data(contentsOf: dstURL).count) ?? 0
                    let a = Artifact()
                    a.$build.id = buildId
                    a.name = dstURL.lastPathComponent
                    a.path = dstURL.path
                    a.contentType = art.contentType
                    a.size = dataSize
                    try await a.save(on: app.db)
                }
            } catch {
                app.logger.error("stepArtifacts persist error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Helpers

    private func ensureJob(key: String, name: String?) async throws -> BuildJob {
        if let existing = try await BuildJob.query(on: app.db)
            .filter(\BuildJob.$build.$id == buildId)
            .filter(\BuildJob.$key == key)
            .first() {
            return existing
        }
        let job = BuildJob(buildID: buildId, key: key, name: name, status: BuildStatus.queued.rawValue)
        try await job.save(on: app.db)
        return job
    }

    private func ensureStep(jobId: UUID, index: Int, name: String?, run: String?) async throws -> BuildStep {
        if let existing = try await BuildStep.query(on: app.db)
            .filter(\BuildStep.$job.$id == jobId)
            .filter(\BuildStep.$index == index)
            .first() {
            return existing
        }
        let step = BuildStep(jobID: jobId, index: index, name: name, run: run, uses: nil, status: BuildStatus.queued.rawValue)
        try await step.save(on: app.db)
        return step
    }
}
