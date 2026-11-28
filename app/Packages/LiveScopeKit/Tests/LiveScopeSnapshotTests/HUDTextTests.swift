import LiveScopeEngine
@testable import LiveScopeUI
import Testing

struct HUDTextTests {
    @Test func `HUD shows fps, p50 and p95 and thermal state`() {
        let text = HUDView.text(for: EngineStatistics(framesPerSecond: 29.6, modelP50: 4.66, modelP95: 9.1, thermal: .fair))
        #expect(text == "30 fps · model 4.7 / 9.1 ms · fair")
    }

    @Test func `debug counters show the SC7 Jaccard and SC8 rail changes`() {
        #expect(HUDView.text(for: StabilityCounters(meanRawJaccard: 0.724, recentRailChanges: 1)) == "Jaccard 0.72 (30 s) · rail changes 1 / 5 s")
        #expect(HUDView.text(for: StabilityCounters(meanRawJaccard: nil, recentRailChanges: 0)) == "Jaccard – (30 s) · rail changes 0 / 5 s")
    }

    @Test func `HUD before the first frame and with an interim catalog`() {
        #expect(HUDView.text(for: EngineStatistics(), isInterimCatalog: true) == "0 fps · model – ms · nominal · interim catalog")
    }
}
