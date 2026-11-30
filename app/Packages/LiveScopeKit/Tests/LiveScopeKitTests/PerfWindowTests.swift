import LiveScopeCore
import Testing

struct PerfWindowTests {
    @Test func `the summary reports fps, drops and nearest-rank percentiles per stage in pipeline order`() {
        var window = PerfWindow(start: 10)
        for value in 1...100 { window.record("encoder", milliseconds: Double(value)) }
        window.record("preprocess", milliseconds: 2)
        for _ in 0..<50 { window.frameAnalysed() }
        #expect(window.framesPerSecond(at: 20) == 5)
        #expect(window.summary(at: 20, delivered: 300) == "t=10s fps=5.0 delivered=300 analysed=50 dropped=250 preprocess=2.0/2.0/2.0 encoder=50.0/95.0/99.0")
    }

    @Test func `percentiles of nothing are nil`() {
        #expect(PerfWindow.percentile([], 50) == nil)
        #expect(PerfWindow.percentile([3, 1, 2], 50) == 2)
    }
}
