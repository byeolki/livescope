import CoreGraphics
import LiveScopeCore
import LiveScopeRender
@testable import LiveScopeUI
import SwiftUI
import Testing

/// w3-app T2: S5 per state, light and dark, through the offscreen renderer (the Spotlight of the ablated feature).
@MainActor
struct CausalSnapshotTests {
    nonisolated static let states: [ScreenState] = [.causalFrozen, .causalLive, .causalInactive, .causalComputing, .causalTailError]

    static func screen(_ state: ScreenState) throws -> some View {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let causal = try #require(fixture.causalContent(for: state))
        var content = fixture.content(for: .liveLive, samplePhotos: [], showsHUD: true)
        content.causal = causal
        content.spotlightFeature = causal.feature
        content.callout = state == .causalInactive ? nil : fixture.callout(for: causal.feature)
        let spotlight = state == .causalInactive ? nil : fixture.spotlight(for: causal.feature)
        let frame = FrameSurface.rendered { size in
            let renderer = try? OffscreenFrameRenderer(pixelSize: size, colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
            return try? renderer?.makeImage(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, spotlight: spotlight))
        }
        return LiveScreen(content: content, frame: frame, insets: LiveScreenSnapshotTests.phoneInsets)
    }

    @Test(arguments: states)
    func `S5 state matches its reference in light and dark`(state: ScreenState) throws {
        let fixture = try LiveScreenSnapshotTests.fixture()
        #expect(try #require(fixture.causalContent(for: state)).screenState == state)
        for scheme in [ColorScheme.light, .dark] {
            let image = try Snapshot.render(try Self.screen(state), size: Snapshot.phoneSize, scheme: scheme, scale: LiveScreenSnapshotTests.referenceScale)
            #if os(iOS)
            try Snapshot.assertMatches(image, named: state.snapshotFileName(isDark: scheme == .dark))
            #else
            #expect(image.width == Int(Snapshot.phoneSize.width))
            #endif
            if Snapshot.isWritingShots {
                let still = try Snapshot.render(try Self.screen(state), size: Snapshot.phoneSize, scheme: scheme, scale: 2)
                let name = state.snapshotFileName(isDark: scheme == .dark).replacingOccurrences(of: ".png", with: ".jpg")
                try Snapshot.writeJPEG(still, to: Snapshot.currentShotsDirectory.appending(path: name))
            }
        }
    }

    @Test func `the control row is never empty: matched or random direction, each with its own title`() {
        let base = CausalContent(feature: 1, featureName: "dog nose", mode: .frozen, control: .matched(2), readout: .computing)
        #expect(base.controlTitle == "Without a comparable feature")
        var fallback = base
        fallback.control = .randomDirection
        #expect(fallback.controlTitle == "Without a random direction")
    }

    @Test func `the change shows a sign and two decimals`() {
        #expect(ReadoutRow.changeText(-0.612) == "−0.61")
        #expect(ReadoutRow.changeText(0.004) == "+0.00")
        #expect(ReadoutRow.changeText(-0.004) == "+0.00")
    }
}
