import CoreGraphics
import LiveScopeCore
import LiveScopeRender
import LiveScopeUI
import SwiftUI
import Testing

/// w3-app T3: S0 and S6 rendered directly, light and dark.
@MainActor
struct IntroSettingsSnapshotTests {
    static let about = AboutInfo(contract: 2, saeID: "4addb00fe6ff", layer: 11, appVersion: "1.0", photoCreditCount: 4_212)

    static func introStill() throws -> CGImage {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 720, height: 720), colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
        return try renderer.makeImage(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, map: fixture.map))
    }

    @Test func `S0 matches its reference in light and dark`() throws {
        let view = IntroView(still: try Self.introStill(), insets: LiveScreenSnapshotTests.phoneInsets)
        try check(view, state: .introDefault)
    }

    @Test func `S6 matches its reference in light and dark`() throws {
        // The page is taller than the phone: anchor it at the top, as the sheet shows it, and clip the rest.
        let view = SettingsView(settings: AppSettings(isDebugBuild: true), about: Self.about, isDebugBuild: true).unscrolled()
            .frame(width: Snapshot.phoneSize.width, height: Snapshot.phoneSize.height, alignment: .top)
            .clipped()
        try check(view, state: .settingsDefault)
    }

    /// Guards against a blank page: the settings rows must change the pixels against the bare header.
    @Test func `S6 content is drawn, not left out`() throws {
        let page = try Snapshot.render(
            SettingsView(settings: AppSettings(isDebugBuild: true), about: Self.about, isDebugBuild: true).unscrolled(),
            size: Snapshot.phoneSize, scheme: .light, scale: 1)
        let header = try Snapshot.render(
            VStack { HStack { Text("Settings").font(Tokens.TypeScale.title); Spacer() }; Spacer() }.padding(Tokens.Space.m)
                .background(Palette.surface.resolve(.light)),
            size: Snapshot.phoneSize, scheme: .light, scale: 1)
        #expect(Snapshot.share(of: page, differingFrom: header) > 0.05)
    }

    @Test func `About carries the credits of 12-licensing, Google's sentence and the real split layer`() {
        let credits = AboutSection.creditsForTesting(layer: 11)
        #expect(credits.contains { $0.contains("Apache License 2.0") && $0.contains("split after block 11") })
        #expect(credits.contains { $0.contains("we make no representations or warranties regarding the license status of each image") })
        #expect(credits.contains { $0.contains("COCO") && $0.contains("no COCO image is shown or redistributed") })
        #expect(credits.contains { $0.contains("Qwen3-VL") })
    }

    func check(_ view: some View, state: ScreenState) throws {
        for scheme in [ColorScheme.light, .dark] {
            let image = try Snapshot.render(view, size: Snapshot.phoneSize, scheme: scheme, scale: LiveScreenSnapshotTests.referenceScale)
            #if os(iOS)
            try Snapshot.assertMatches(image, named: state.snapshotFileName(isDark: scheme == .dark))
            #else
            #expect(image.width == Int(Snapshot.phoneSize.width))
            #endif
            if Snapshot.isWritingShots {
                let still = try Snapshot.render(view, size: Snapshot.phoneSize, scheme: scheme, scale: 2)
                let name = state.snapshotFileName(isDark: scheme == .dark).replacingOccurrences(of: ".png", with: ".jpg")
                try Snapshot.writeJPEG(still, to: Snapshot.currentShotsDirectory.appending(path: name))
            }
        }
    }
}
