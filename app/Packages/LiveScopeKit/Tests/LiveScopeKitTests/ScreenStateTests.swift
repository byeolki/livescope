import LiveScopeCore
import Testing

struct ScreenStateTests {
    @Test func `SC10: the allowlist is empty`() {
        #expect(ScreenState.pendingStates.isEmpty)
    }

    @Test func `allowlist holds every state not yet snapshotted`() {
        #expect(ScreenState.pendingStates.count == ScreenState.allCases.count - ScreenState.snapshottedStates.count)
        #expect(ScreenState.pendingStates.isDisjoint(with: ScreenState.snapshottedStates))
        #expect(ScreenState.snapshottedStates == Set(ScreenState.allCases))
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
