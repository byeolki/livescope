import Foundation
import LiveScopeCore
import Testing

/// w3-app T3 acceptance: the first launch shows no permission prompt.
struct LaunchFlowTests {
    @Test(arguments: [CameraAccess.notDetermined, .authorized, .denied])
    func `the first launch always opens the intro, whatever the camera state`(access: CameraAccess) {
        #expect(LaunchFlow.initialScreen(hasSeenIntro: false, access: access) == .intro)
    }

    @Test func `the camera prompt appears only when the person presses Start`() {
        #expect(LaunchFlow.start(access: .notDetermined) == .requestAccess)
        #expect(LaunchFlow.start(access: .authorized) == .startCamera)
        #expect(LaunchFlow.start(access: .denied) == .showDenied)
    }

    @Test func `later launches open S1 directly`() {
        #expect(LaunchFlow.initialScreen(hasSeenIntro: true, access: .authorized) == .live)
        #expect(LaunchFlow.initialScreen(hasSeenIntro: true, access: .notDetermined) == .awaitingStart)
        #expect(LaunchFlow.initialScreen(hasSeenIntro: true, access: .denied) == .cameraDenied)
    }

    @Test func `settings defaults follow the spec and the slider range clamps`() throws {
        var settings = AppSettings(isDebugBuild: false)
        #expect(settings.overlayStrength == 0.6 && !settings.showsHUD && !settings.showsUnlabelled && !settings.hasSeenIntro)
        #expect(AppSettings(isDebugBuild: true).showsHUD)
        settings.setOverlayStrength(1.4)
        #expect(settings.overlayStrength == 0.9)
        settings.setOverlayStrength(0.1)
        #expect(settings.overlayStrength == 0.3)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}

