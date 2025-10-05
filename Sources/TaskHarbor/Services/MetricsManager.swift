import Vapor

actor MetricsManager {
    private var counters: [String: Int] = [:]
    // 简单 summary 支持：记录 sum 与 count
    private var summaries: [String: (sum: Double, count: Int)] = [:]

    func inc(_ name: String, by n: Int = 1) {
        counters[name, default: 0] += n
    }

    func observeSeconds(_ name: String, value: Double) {
        let cur = summaries[name] ?? (0, 0)
        summaries[name] = (cur.sum + value, cur.count + 1)
    }

    func renderPrometheus() -> String {
        var lines: [String] = []

        // counters
        for (k, v) in counters.sorted(by: { $0.key < $1.key }) {
            lines.append("# TYPE \(k) counter")
            lines.append("\(k) \(v)")
        }

        // summaries as _count/_sum
        for (k, agg) in summaries.sorted(by: { $0.key < $1.key }) {
            lines.append("# TYPE \(k) summary")
            lines.append("\(k)_count \(agg.count)")
            lines.append("\(k)_sum \(agg.sum)")
        }

        return lines.joined(separator: "\n") + "\n"
    }
}

extension Application {
    private struct MetricsKey: StorageKey { typealias Value = MetricsManager }
    var metrics: MetricsManager {
        get {
            if let m = storage[MetricsKey.self] { return m }
            let m = MetricsManager()
            storage[MetricsKey.self] = m
            return m
        }
        set { storage[MetricsKey.self] = newValue }
    }
}