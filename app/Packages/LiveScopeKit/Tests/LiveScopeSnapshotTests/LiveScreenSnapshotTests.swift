import CoreGraphics
import LiveScopeCore
import LiveScopeRender
import LiveScopeUI
import SwiftUI
import Testing

/// Snapshotted S1 and S2 states, light and dark, through the offscreen frame renderer (07 section 1, SC10).
/// References come from the iOS Simulator run; the macOS run renders them as a smoke check only, because
/// text rasterises differently on the two platforms.
@MainActor
struct LiveScreenSnapshotTests {
    static let referenceScale: CGFloat = 1
    static let phoneInsets = EdgeInsets(top: 54, leading: 0, bottom: 34, trailing: 0)

    static func fixture() throws -> FixtureContent {
        try #require(FixtureContent.load(
            analysisURL: Snapshot.fixturesDirectory.appending(path: "frame-analysis.json"),
            photoURL: Snapshot.fixturesDirectory.appending(path: "frame.jpg"),
            catalogDirectory: Snapshot.fixturesDirectory.appending(path: "StubCatalog")))
    }

    static func screen(_ state: ScreenState, scene: FixtureScene, scale: CGFloat) throws -> some View {
        let fixture = try fixture()
        let samplePhotos = [try scene.cameraImage(size: CGSize(width: 28, height: 28), spotlight: nil)]
        let content = fixture.content(for: state, samplePhotos: samplePhotos, showsHUD: true)
        let frame: FrameSurface = switch state {
        case .liveCameraDenied, .liveCameraUnavailable, .liveModelError: .none
        default: .rendered { size in
            let renderer = try? OffscreenFrameRenderer(
                pixelSize: CGSize(width: size.width * scale, height: size.height * scale),
                colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
            let showsMap = state != .liveLoadingModel && state != .liveNoFeatures
            return try? renderer?.makeImage(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, map: showsMap ? fixture.map : nil))
        }
        }
        return LiveScreen(content: content, frame: frame, insets: phoneInsets)
    }

    @Test(arguments: ScreenState.snapshottedStates.filter { $0.screen == .live }.sorted { $0.rawValue < $1.rawValue })
    func `S1 state matches its reference in light and dark`(state: ScreenState) throws {
        let scene = try FixtureScene()
        for scheme in [ColorScheme.light, .dark] {
            let view = try Self.screen(state, scene: scene, scale: Self.referenceScale)
            let image = try Snapshot.render(view, size: Snapshot.phoneSize, scheme: scheme, scale: Self.referenceScale)
            #if os(iOS)
            try Snapshot.assertMatches(image, named: state.snapshotFileName(isDark: scheme == .dark))
            #else
            #expect(image.width == Int(Snapshot.phoneSize.width * Self.referenceScale))
            #endif
            if Snapshot.isWritingShots {
                #if os(iOS)
                let device = "iphone"
                #else
                let device = "mac"
                #endif
                let still = try Snapshot.render(try Self.screen(state, scene: scene, scale: 2), size: Snapshot.phoneSize, scheme: scheme, scale: 2)
                let name = state.snapshotFileName(isDark: scheme == .dark).replacingOccurrences(of: ".png", with: ".jpg")
                try Snapshot.writeJPEG(still, to: Snapshot.currentShotsDirectory.appending(path: "\(device)-\(name)"))
            }
        }
    }

    @Test func `every state outside the pending allowlist has light and dark references`() {
        let missing = ScreenState.allCases
            .filter { !ScreenState.pendingStates.contains($0) }
            .flatMap { [$0.snapshotFileName(isDark: false), $0.snapshotFileName(isDark: true)] }
            .filter { !FileManager.default.fileExists(atPath: Snapshot.referenceDirectory.appending(path: $0).path) }
        #expect(missing.isEmpty, "missing references: \(missing)")
    }

    @Test func `pending states never have stale references`() {
        let stale = ScreenState.pendingStates
            .flatMap { [$0.snapshotFileName(isDark: false), $0.snapshotFileName(isDark: true)] }
            .filter { FileManager.default.fileExists(atPath: Snapshot.referenceDirectory.appending(path: $0).path) }
        #expect(stale.isEmpty, "remove \(stale) from pendingStates")
    }
}
