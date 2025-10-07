import Foundation

public struct NoopLogSink: LogSink {
    public init() {}
    public func stepOutput(jobKey: String, index: Int, stdout: String, stderr: String) {}
}