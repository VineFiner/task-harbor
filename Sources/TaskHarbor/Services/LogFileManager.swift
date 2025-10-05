import Foundation
import Vapor

struct LogSlice: Content {
    let lines: [String]
    let nextOffset: Int?
}

actor LogFileManager {
    private let baseDir: URL
    private let fm = FileManager.default

    init(baseDirectory: URL) {
        self.baseDir = baseDirectory
    }

    func logFileURL(buildID: UUID) -> URL {
        baseDir.appendingPathComponent("data").appendingPathComponent("logs").appendingPathComponent("\(buildID).log")
    }

    func ensureParent(for url: URL) throws {
        let dir = url.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    // Append a line to build log (line-based)
    func append(buildID: UUID, line: String) throws {
        try append(buildID: buildID, text: line + "\n")
    }

    // Append raw text (no newline enforced), for bulk writes
    func append(buildID: UUID, text: String) throws {
        let url = logFileURL(buildID: buildID)
        try ensureParent(for: url)
        let data = text.data(using: .utf8) ?? Data()
        if fm.fileExists(atPath: url.path) {
            if let handle = try? FileHandle(forWritingTo: url) {
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } else {
                try data.write(to: url, options: .atomic)
            }
        } else {
            try data.write(to: url, options: .atomic)
        }
    }

    // Read lines with offset + limit for pagination
    func read(buildID: UUID, offset: Int, limit: Int) throws -> LogSlice {
        let url = logFileURL(buildID: buildID)
        guard fm.fileExists(atPath: url.path) else {
            return LogSlice(lines: [], nextOffset: nil)
        }
        let content = try String(contentsOf: url, encoding: .utf8)
        let allLines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let start = max(0, min(offset, allLines.count))
        let end = max(start, min(start + max(1, limit), allLines.count))
        let slice = Array(allLines[start..<end])
        let next = end < allLines.count ? end : nil
        return LogSlice(lines: slice, nextOffset: next)
    }
}

// Application Storage registration
extension Application {
    private struct LogFileManagerKey: StorageKey { typealias Value = LogFileManager }

    var logFiles: LogFileManager {
        get {
            guard let value = self.storage[LogFileManagerKey.self] else {
                fatalError("LogFileManager not configured. Set app.logFiles in configure(_:)")
            }
            return value
        }
        set { self.storage[LogFileManagerKey.self] = newValue }
    }
}