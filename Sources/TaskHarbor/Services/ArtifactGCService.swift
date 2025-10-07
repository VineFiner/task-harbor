import Foundation
import Vapor

final class ArtifactGCService {
    private let artifactsDir: URL
    private let fm = FileManager.default

    init(baseDirectory: URL) {
        self.artifactsDir = baseDirectory.appendingPathComponent("data/artifacts", isDirectory: true)
        try? fm.createDirectory(at: self.artifactsDir, withIntermediateDirectories: true)
    }

    func gc(retainDays: Int, quotaGB: Int) {
        // 1) 按保留期清理
        let now = Date()
        let ttl: TimeInterval = Double(retainDays) * 24 * 3600
        if let builds = try? fm.contentsOfDirectory(at: artifactsDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
            for dir in builds {
                guard let mtime = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { continue }
                if now.timeIntervalSince(mtime) > ttl {
                    try? fm.removeItem(at: dir)
                }
            }
        }
        // 2) 粗略容量控制（超过配额则按最老先删）
        let quotaBytes = Int64(quotaGB) * 1024 * 1024 * 1024
        var entries: [(URL, Int64, Date)] = []
        var total: Int64 = 0
        if let builds = try? fm.contentsOfDirectory(at: artifactsDir, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles]) {
            for dir in builds {
                var size: Int64 = 0
                if let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
                    for case let fileURL as URL in enumerator {
                        size += (Int64((try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
                    }
                }
                let mtime = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date.distantPast
                entries.append((dir, size, mtime))
                total += size
            }
        }
        if total > quotaBytes {
            for (url, size, _) in entries.sorted(by: { $0.2 < $1.2 }) {
                try? fm.removeItem(at: url)
                total -= size
                if total <= quotaBytes { break }
            }
        }
    }
}