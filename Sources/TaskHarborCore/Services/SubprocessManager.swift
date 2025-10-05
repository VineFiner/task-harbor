import Foundation
import Logging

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

    public func executeShell(_ command: String,
                             in directory: URL? = nil,
                             env: [String: String] = [:],
                             timeout: TimeInterval? = nil) async throws -> SubprocessResult {
        logger.info("Execute shell: \(command)")
        if stopped {
            return SubprocessResult(exitCode: 130, standardOutput: "", standardError: "SubprocessManager stopped")
        }

        let effectiveTimeout = timeout ?? defaultTimeout

        // Merge environments: current process env overridden by provided env
        var envMerged = ProcessInfo.processInfo.environment
        for (k, v) in env { envMerged[k] = v }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-lc", command]
        process.environment = envMerged
        if let dir = directory {
            process.currentDirectoryURL = dir
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return SubprocessResult(exitCode: 1, standardOutput: "", standardError: "Failed to start process: \(error.localizedDescription)")
        }

        let deadline = Date().addingTimeInterval(effectiveTimeout)
        // Polling loop to enforce timeout with terminate -> kill escalation
        while process.isRunning {
            if Date() >= deadline {
                // Timeout: try graceful terminate, then force kill
                process.terminate() // SIGTERM
                // Small grace period
                usleep(200_000) // 200ms
                if process.isRunning {
                    let pid = process.processIdentifier
                    #if canImport(Darwin)
                    _ = Darwin.kill(pid, SIGKILL)
                    #elseif canImport(Glibc)
                    _ = Glibc.kill(pid, SIGKILL)
                    #endif
                }
                // Collect outputs after timeout
                let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let stderrData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
                let stderr = String(data: stderrData, encoding: .utf8) ?? ""
                return SubprocessResult(exitCode: 124,
                                        standardOutput: stdout,
                                        standardError: "Timeout exceeded (\(Int(effectiveTimeout))s)" + (stderr.isEmpty ? "" : "\n" + stderr))
            }
            // Sleep briefly to avoid busy waiting
            usleep(50_000) // 50ms
        }

        process.waitUntilExit()
        let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = errPipe.fileHandleForReading.readDataToEndOfFile()
        let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderr = String(data: stderrData, encoding: .utf8) ?? ""
        let code = process.terminationStatus

        return SubprocessResult(exitCode: code, standardOutput: stdout, standardError: stderr)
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