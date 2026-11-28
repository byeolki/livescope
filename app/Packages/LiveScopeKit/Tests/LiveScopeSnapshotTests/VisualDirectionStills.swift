import LiveScopeCore
import LiveScopeUI
import SwiftUI
import Testing

/// Renders the T7 visual-direction stills (ADR-030) into docs/plans/livescope-w1-app.shots/visual-direction/.
/// iPhone size comes from the iOS Simulator run, the Mac window size from the macOS run. Opt-in with
/// LIVESCOPE_WRITE_SHOTS=1 (TEST_RUNNER_LIVESCOPE_WRITE_SHOTS=1 under xcodebuild).
@MainActor
@Suite(.enabled(if: Snapshot.isWritingShots, "set LIVESCOPE_WRITE_SHOTS=1 to write stills"))
struct VisualDirectionStills {
    #if os(iOS)
    static let device = ("iphone", Snapshot.phoneSize, DeviceInsets.phone)
    #else
    static let device = ("mac", Snapshot.macSize, DeviceInsets.mac)
    #endif

    @Test(arguments: VisualDirection.allCases)
    func `write composed stills`(direction: VisualDirection) throws {
        let scene = try FixtureScene()
        let (deviceName, size, insets) = Self.device
        let area = ComposedStill.cameraArea(direction: direction, size: size, insets: insets)
        for screen in MockScreen.allCases {
            let camera = try scene.cameraImage(size: area.size, spotlight: screen == .live ? scene.spotlight : scene.spotlight)
            for scheme in [ColorScheme.light, .dark] {
                let still = ComposedStill(direction: direction, screen: screen, size: size, insets: insets, scene: scene, cameraImage: camera, cameraArea: area)
                let image = try Snapshot.render(still, size: size, scheme: scheme)
                let name = "\(direction.rawValue)-\(screen.rawValue)-\(deviceName)-\(scheme == .dark ? "dark" : "light").png"
                try Snapshot.writePNG(image, to: Snapshot.shotsDirectory.appending(path: "visual-direction/\(name)"))
            }
        }
    }
}
