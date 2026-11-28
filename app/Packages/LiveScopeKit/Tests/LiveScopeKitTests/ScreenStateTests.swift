import LiveScopeCore
import Testing

struct ScreenStateTests {
    @Test func `after w2 the allowlist holds exactly the S0, S5 and S6 states`() {
        #expect(ScreenState.pendingStates == Set(ScreenState.allCases.filter { [.intro, .causal, .settings].contains($0.screen) }))
    }

    @Test func `allowlist holds every state not yet snapshotted`() {
        #expect(ScreenState.pendingStates.count == ScreenState.allCases.count - ScreenState.snapshottedStates.count)
        #expect(ScreenState.pendingStates.isDisjoint(with: ScreenState.snapshottedStates))
        #expect(ScreenState.snapshottedStates.allSatisfy { [.live, .inspector, .browser, .featureDetail].contains($0.screen) })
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
