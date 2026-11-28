import LiveScopeCore
import Testing

struct LatencyStatsTests {
    @Test func `percentiles of a known sequence`() {
        var stats = LatencyStats(capacity: 120)
        for value in 1...100 { stats.record(Double(value)) }
        #expect(stats.p50 == 50)
        #expect(stats.p95 == 95)
        #expect(stats.percentile(100) == 100)
        #expect(stats.percentile(0) == 1)
    }

    @Test func `empty stats have no percentile`() {
        #expect(LatencyStats().p50 == nil)
    }

    @Test func `ring buffer wraps and drops the oldest`() {
        var stats = LatencyStats(capacity: 4)
        for value in [100.0, 100, 100, 100, 1, 2, 3, 4] { stats.record(value) }
        #expect(stats.count == 4)
        #expect(stats.p50 == 2)
        #expect(stats.percentile(100) == 4)
    }

    @Test func `frame rate over a sliding window`() {
        var counter = FrameRateCounter(window: 2)
        for frame in 0...90 { counter.record(at: Double(frame) / 30) }
        #expect(abs(counter.framesPerSecond - 30) < 0.01)
        counter.record(at: 10)
        #expect(counter.framesPerSecond == 0)
    }
}
