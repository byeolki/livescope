import LiveScopeCore
import Testing

struct ScreenStateTests {
    @Test func `w1 allowlist holds every state except the six S1 states`() {
        #expect(ScreenState.pendingStates.count == ScreenState.allCases.count - 6)
        #expect(ScreenState.pendingStates.isDisjoint(with: ScreenState.w1States))
        #expect(ScreenState.w1States.allSatisfy { $0.screen == .live })
    }

    @Test func `launch argument accepts full ids and S1 state names`() {
        #expect(ScreenState(launchArgument: "sampleMode") == .liveSampleMode)
        #expect(ScreenState(launchArgument: "S2-empty") == .inspectorEmpty)
        #expect(ScreenState(launchArgument: "nope") == nil)
    }

    @Test func `snapshot names follow screen-state-appearance`() {
        #expect(ScreenState.liveModelError.snapshotFileName(isDark: true) == "S1-modelError-dark.png")
        #expect(ScreenState.liveModelError.stateName == "modelError")
    }
}
