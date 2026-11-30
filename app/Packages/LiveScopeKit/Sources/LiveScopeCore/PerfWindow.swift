/// Per-stage latency and throughput over a time window, for the QA perf log and the Mac pipeline benchmark.
public struct PerfWindow: Equatable, Sendable {
    /// Stages in pipeline order; `record` accepts only these.
    public static let stages = ["preprocess", "encoder", "topk", "decode", "rail", "frame", "tail"]

    public let start: Double
    public private(set) var samples: [String: [Double]] = [:]
    public private(set) var analysed = 0

    /// - Parameter start: window start in seconds (any monotonic clock, the same one passed to `summary`).
    public init(start: Double) {
        self.start = start
    }

    public mutating func record(_ stage: String, milliseconds: Double) {
        precondition(Self.stages.contains(stage), "unknown stage \(stage)")
        samples[stage, default: []].append(milliseconds)
    }

    public mutating func frameAnalysed() {
        analysed += 1
    }

    /// Nearest-rank percentile (`p` in 0...100), or nil without samples.
    public static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let rank = Int((p / 100 * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }

    /// Analysed frames per second over the window.
    public func framesPerSecond(at now: Double) -> Double {
        let elapsed = now - start
        return elapsed > 0 ? Double(analysed) / elapsed : 0
    }

    /// One log line: elapsed seconds, analysed fps, frames delivered and dropped, then p50/p95/p99 per stage in ms.
    /// - Parameter delivered: frames the source produced in the window; the rest of `analysed` were dropped.
    public func summary(at now: Double, delivered: Int) -> String {
        var parts = [
            String(format: "t=%.0fs", now - start), String(format: "fps=%.1f", framesPerSecond(at: now)),
            "delivered=\(delivered)", "analysed=\(analysed)", "dropped=\(max(delivered - analysed, 0))",
        ]
        for stage in Self.stages {
            guard let values = samples[stage], let p50 = Self.percentile(values, 50), let p95 = Self.percentile(values, 95),
                  let p99 = Self.percentile(values, 99) else { continue }
            parts.append(String(format: "%@=%.1f/%.1f/%.1f", stage, p50, p95, p99))
        }
        return parts.joined(separator: " ")
    }
}
