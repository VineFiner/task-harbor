import Foundation

/// 行式日志回调接口（与 BuildEventReporter.stepOutput 对齐）
/// 最佳实践：在实现中进行异步缓冲与批量上报（此处仅定义协议）
public protocol LogSink: Sendable {
    /// 步骤输出（标准输出与错误输出按需回调）
    func stepOutput(jobKey: String, index: Int, stdout: String, stderr: String)
}