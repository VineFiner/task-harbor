import Foundation
import Vapor

final class WorkspaceManager {
    private let baseDir: URL
    private let fm = FileManager.default

    init(baseDirectory: URL) {
        self.baseDir = baseDirectory.appendingPathComponent("data/workspaces", isDirectory: true)
        try? fm.createDirectory(at: self.baseDir, withIntermediateDirectories: true)
    }

    func create(buildId: UUID) throws -> URL {
        let dir = baseDir.appendingPathComponent(buildId.uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func cleanup(buildId: UUID, keep: Bool) {
        guard !keep else { return }
        let dir = baseDir.appendingPathComponent(buildId.uuidString, isDirectory: true)
        try? fm.removeItem(at: dir)
    }

    func cleanupExpired(retainDays: Int) {
        let now = Date()
        let keepInterval: TimeInterval = Double(retainDays) * 24 * 3600
        if let items = try? fm.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
            for url in items {
                guard let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                      let mtime = attrs.contentModificationDate else { continue }
                if now.timeIntervalSince(mtime) > keepInterval {
                    try? fm.removeItem(at: url)
                }
            }
        }
    }

    func isWritable() -> Bool {
        let test = baseDir.appendingPathComponent(".probe-\(UUID().uuidString)")
        do {
            try "ok".data(using: .utf8)!.write(to: test)
            try fm.removeItem(at: test)
            return true
        } catch { return false }
    }
}