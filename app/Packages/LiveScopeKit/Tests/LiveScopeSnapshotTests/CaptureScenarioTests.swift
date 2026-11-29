import LiveScopeCore
@testable import LiveScopeUI
import Testing

@MainActor
struct CaptureScenarioTests {
    @Test func `the capture scenario parses sample, level and the next step`() throws {
        let scenario = try #require(CaptureScenario(arguments: ["app", "-livescopeScenario", "sample=2;level=mid;then=inspect"]))
        #expect(scenario.sampleIndex == 2 && scenario.level == .mid && scenario.then == .inspect)
        #expect(CaptureScenario(arguments: ["app"]) == nil)
        #expect(CaptureScenario(arguments: ["app", "-livescopeScenario", "then=bogus"])?.then == nil)
    }
}
