import CoreGraphics
import LiveScopeCore
import LiveScopeRender
import LiveScopeUI
import SwiftUI
import Testing

/// w2-app T5 acceptance: S1 live per level on one fixture frame, light and dark, and the level rules on it.
@MainActor
struct LevelSnapshotTests {
    @Test(arguments: MatryoshkaLevel.allCases)
    func `S1 live at each level matches its reference`(level: MatryoshkaLevel) throws {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let (rail, map) = fixture.railAndMap(at: level)
        let content = fixture.content(for: .liveLive, samplePhotos: [], showsHUD: true, level: level)
        #expect(content.rail == rail)
        let frame = FrameSurface.rendered { size in
            let renderer = try? OffscreenFrameRenderer(
                pixelSize: CGSize(width: size.width, height: size.height), colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
            return try? renderer?.makeImage(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, map: map))
        }
        for scheme in [ColorScheme.light, .dark] {
            let view = LiveScreen(content: content, frame: frame, insets: LiveScreenSnapshotTests.phoneInsets)
            let image = try Snapshot.render(view, size: Snapshot.phoneSize, scheme: scheme, scale: LiveScreenSnapshotTests.referenceScale)
            #if os(iOS)
            try Snapshot.assertMatches(image, named: "S1-live-level-\(level.title.lowercased())-\(scheme == .dark ? "dark" : "light").png")
            #else
            #expect(image.width == Int(Snapshot.phoneSize.width))
            #endif
        }
    }

    @Test func `the rail holds only features visible at the level, with reserved slots for the newest group`() throws {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let layout = fixture.featureFrame.layout
        let filter = LevelFilter(layout: layout)
        for level in MatryoshkaLevel.allCases {
            let rail = fixture.railAndMap(at: level).rail
            let features = rail.compactMap { $0?.feature }
            #expect(features.allSatisfy { $0 < filter.featureBound(at: level) }, "level \(level)")
            if level != .coarse {
                for slot in 0..<FeatureStabilizer.reservedCount {
                    if let feature = rail[slot]?.feature { #expect(layout.group(ofFeature: feature) == level.group) }
                }
            }
        }
    }

    @Test func `the Map only colours patches of features in the level's rail`() throws {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let coarse = fixture.railAndMap(at: .coarse)
        let used = Set(coarse.map?.slots.filter { $0 != MapOverlay.noSlot } ?? [])
        let filled = Set(coarse.rail.enumerated().compactMap { $0.element == nil ? nil : UInt8($0.offset) })
        #expect(used.isSubset(of: filled))
    }
}
