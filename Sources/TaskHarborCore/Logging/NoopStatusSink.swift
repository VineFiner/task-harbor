import Foundation

public struct NoopStatusSink: StatusSink {
    public init() {}
    public func jobStarted(key: String, name: String?) {}
    public func jobFinished(key: String, name: String?, success: Bool, errorMessage: String?) {}
    public func stepStarted(jobKey: String, index: Int, name: String?, run: String?) {}
    public func stepFinished(jobKey: String, index: Int, success: Bool, exitCode: Int32, errorMessage: String?) {}
}