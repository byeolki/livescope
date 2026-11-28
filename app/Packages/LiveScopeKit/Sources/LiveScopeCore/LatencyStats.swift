/// Model latency percentiles over the last `capacity` frames (05 section 9).
public struct LatencyStats: Equatable, Sendable {
    public static let defaultCapacity = 120

    public let capacity: Int
    private var samples: [Double] = []
    private var nextSlot = 0

    public init(capacity: Int = Self.defaultCapacity) {
        precondition(capacity > 0, "capacity must be positive")
        self.capacity = capacity
        samples.reserveCapacity(capacity)
    }

    public var count: Int { samples.count }

    /// Adds one sample in milliseconds, overwriting the oldest once the ring is full.
    public mutating func record(_ milliseconds: Double) {
        if samples.count < capacity {
            samples.append(milliseconds)
        } else {
            samples[nextSlot] = milliseconds
        }
        nextSlot = (nextSlot + 1) % capacity
    }

    /// Nearest-rank percentile (`p` in 0...100), or nil with no samples.
    public func percentile(_ p: Double) -> Double? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let rank = Int((p / 100 * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }

    public var p50: Double? { percentile(50) }
    public var p95: Double? { percentile(95) }
}

/// Displayed outputs per second over a sliding window (05 section 9: the last 2 s).
public struct FrameRateCounter: Equatable, Sendable {
    public static let defaultWindow = 2.0

    public let window: Double
    private var timestamps: [Double] = []

    public init(window: Double = Self.defaultWindow) {
        self.window = window
    }

    /// Records a displayed output at `time` seconds (monotonic clock).
    public mutating func record(at time: Double) {
        timestamps.append(time)
        timestamps.removeAll { $0 <= time - window }
    }

    /// Frames per second over the window ending at the newest sample.
    public var framesPerSecond: Double {
        guard let first = timestamps.first, let last = timestamps.last, last > first else { return 0 }
        return Double(timestamps.count - 1) / (last - first)
    }
}
