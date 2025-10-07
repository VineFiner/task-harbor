import Foundation

public struct NoopArtifactSink: ArtifactSink {
    public init() {}
    public func stepArtifacts(jobKey: String, index: Int, artifacts: [ProducedArtifact]) {}
}