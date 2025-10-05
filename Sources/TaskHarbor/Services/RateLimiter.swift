import Foundation

actor RateLimiter {
    private struct Window {
        var start: TimeInterval
        var count: Int
    }

    private var windows: [String: Window] = [:]
    private let limit: Int
    private let windowSec: TimeInterval

    init(limit: Int, windowSec: TimeInterval) {
        self.limit = limit
        self.windowSec = windowSec
    }

    func allow(key: String) -> Bool {
        let now = Date().timeIntervalSince1970
        if var w = windows[key] {
            if now - w.start >= windowSec {
                w.start = now
                w.count = 1
                windows[key] = w
                return true
            } else {
                if w.count < limit {
                    w.count += 1
                    windows[key] = w
                    return true
                } else {
                    return false
                }
            }
        } else {
            windows[key] = .init(start: now, count: 1)
            return true
        }
    }
}