import CoreGraphics
import Foundation
import LiveScopeCore
import LiveScopeRender
import LiveScopeUI
import SwiftUI
import Testing

/// QA: the Mac window's layout, offscreen at its minimum size and a large size of the same fixed aspect
/// (05 section 10), so no window is opened. Runs only when `LIVESCOPE_QA_DIR` names an output folder.
@MainActor
struct MacLayoutQATests {
    nonisolated static var outputDirectory: URL? { ProcessInfo.processInfo.environment["LIVESCOPE_QA_DIR"].map { URL(filePath: $0) } }
    static let sizes: [(name: String, size: CGSize)] = [("min-430x900", CGSize(width: 430, height: 900)), ("large-860x1800", CGSize(width: 860, height: 1800))]

    static func liveScreen(_ state: ScreenState, fixture: FixtureContent, samplePhotos: [CGImage]) -> some View {
        var content = fixture.content(for: state, samplePhotos: samplePhotos, showsHUD: true)
        var spotlight: SpotlightOverlay?
        if state == .causalFrozen, let causal = fixture.causalContent(for: state) {
            content = fixture.content(for: .liveLive, samplePhotos: samplePhotos, showsHUD: true)
            content.causal = causal
            content.spotlightFeature = causal.feature
            content.callout = fixture.callout(for: causal.feature)
            spotlight = fixture.spotlight(for: causal.feature)
        }
        let map = spotlight == nil ? fixture.map : nil
        let frame = FrameSurface.rendered { size in
            let renderer = try? OffscreenFrameRenderer(
                pixelSize: CGSize(width: size.width * 2, height: size.height * 2), colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
            return try? renderer?.makeImage(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, spotlight: spotlight, map: map))
        }
        return LiveScreen(content: content, frame: frame)
    }

    @Test(.enabled(if: outputDirectory != nil))
    func `the Mac window lays out every main screen at its minimum and a large size`() throws {
        let directory = try #require(Self.outputDirectory)
        let fixture = try LiveScreenSnapshotTests.fixture()
        let scene = try FixtureScene()
        let samplePhotos = [try scene.cameraImage(size: CGSize(width: 56, height: 56), spotlight: nil)]
        let bundle = try BrowserDetailSnapshotTests.bundle()
        let labelled = try #require(bundle.catalog.features.first { $0.labelShown }).id
        let screens: [(String, AnyView)] = [
            ("S0-default", AnyView(IntroView(still: try IntroSettingsSnapshotTests.introStill()))),
            ("S1-sampleMode", AnyView(Self.liveScreen(.liveSampleMode, fixture: fixture, samplePhotos: samplePhotos))),
            ("S2-frozenSample", AnyView(Self.liveScreen(.inspectorFrozenSample, fixture: fixture, samplePhotos: samplePhotos))),
            ("S3-default", AnyView(BrowserDetailSnapshotTests.browser(.browserDefault, bundle: bundle))),
            ("S4-default", AnyView(FeatureDetailView(detail: FeatureDetail(feature: labelled, catalog: bundle.catalog, images: CatalogImages(bundle: bundle))))),
            ("S5-frozen", AnyView(Self.liveScreen(.causalFrozen, fixture: fixture, samplePhotos: samplePhotos))),
            // The page is taller than the window: anchored at the top as the sheet opens, the rest clipped.
            ("S6-default", AnyView(SettingsView(settings: AppSettings(isDebugBuild: true), about: IntroSettingsSnapshotTests.about, isDebugBuild: true)
                .unscrolled().frame(width: Self.sizes[0].size.width, height: Self.sizes[0].size.height, alignment: .top).clipped())),
        ]
        for (name, view) in screens {
            for (sizeName, size) in Self.sizes {
                for scheme in [ColorScheme.light, .dark] {
                    // As the Mac app shows it: the 430 x 900 layout scaled to the window.
                    let window = PhoneScaledLayout(designSize: Self.sizes[0].size) { view }
                    let image = try Snapshot.render(window, size: size, scheme: scheme, scale: 1)
                    #expect(image.width == Int(size.width) && image.height == Int(size.height))
                    try Snapshot.writePNG(image, to: directory.appending(path: "mac-\(sizeName)-\(name)-\(scheme == .dark ? "dark" : "light").png"))
                }
            }
        }
    }
}
