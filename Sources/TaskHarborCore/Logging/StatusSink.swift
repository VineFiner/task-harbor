import Foundation

/// 状态上报回调接口（与 BuildEventReporter 状态方法对齐）
/// 最佳实践：在实现中进行异步缓冲与上报（此处仅定义协议）
public protocol StatusSink: Sendable {
    func jobStarted(key: String, name: String?)
    func jobFinished(key: String, name: String?, success: Bool, errorMessage: String?)
    func stepStarted(jobKey: String, index: Int, name: String?, run: String?)
    func stepFinished(jobKey: String, index: Int, success: Bool, exitCode: Int32, errorMessage: String?)
}