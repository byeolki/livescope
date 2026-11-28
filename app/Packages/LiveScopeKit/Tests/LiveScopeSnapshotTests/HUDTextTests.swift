import LiveScopeEngine
@testable import LiveScopeUI
import Testing

struct HUDTextTests {
    @Test func `HUD shows fps, p50 and p95 and thermal state`() {
        let text = HUDView.text(for: EngineStatistics(framesPerSecond: 29.6, modelP50: 4.66, modelP95: 9.1, thermal: .fair))
        #expect(text == "30 fps · model 4.7 / 9.1 ms · fair")
    }

    @Test func `HUD before the first frame and with an interim catalog`() {
        #expect(HUDView.text(for: EngineStatistics(), isInterimCatalog: true) == "0 fps · model – ms · nominal · interim catalog")
    }
}
