import Foundation

/// 制品回调接口（与 BuildEventReporter.stepArtifacts 对齐）
/// 最佳实践：在实现中完成上传/上报或落盘索引（此处仅定义协议）
public protocol ArtifactSink: Sendable {
    func stepArtifacts(jobKey: String, index: Int, artifacts: [ProducedArtifact])
}