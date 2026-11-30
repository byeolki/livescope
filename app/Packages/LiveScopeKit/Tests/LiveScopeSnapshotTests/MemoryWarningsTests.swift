import notify
@testable import LiveScopeUI
import Testing

/// macOS delivers `com.apple.system.lowmemory` only when root posts it, so performance runs post the app's own name.
struct MemoryWarningsTests {
    @Test func `posting the QA name calls the handler`() async throws {
        var calls = 0
        let warnings = MemoryWarnings { calls += 1 }
        notify_post(MemoryWarnings.qaNotificationName)
        for _ in 0..<100 where calls == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(calls == 1)
        withExtendedLifetime(warnings) {}
    }
}
