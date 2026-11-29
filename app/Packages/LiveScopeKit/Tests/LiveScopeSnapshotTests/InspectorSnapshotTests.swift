import CoreGraphics
import LiveScopeCore
import LiveScopeUI
import SwiftUI
import Testing

/// S2 sheet content rendered directly (07 section 1), light and dark.
@MainActor
struct InspectorSnapshotTests {
    static let size = CGSize(width: 402, height: 420)

    @Test(arguments: [ScreenState.inspectorDefault, .inspectorEmpty, .inspectorFrozenSample])
    func `S2 state matches its reference in light and dark`(state: ScreenState) throws {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let content = fixture.content(for: state, samplePhotos: [], showsHUD: false)
        let inspection = try #require(content.inspection)
        #expect(inspection.screenState == state)
        for scheme in [ColorScheme.light, .dark] {
            let view = InspectorPanel(inspection: inspection).background(Palette.page.resolve(scheme))
            let image = try Snapshot.render(view, size: Self.size, scheme: scheme, scale: LiveScreenSnapshotTests.referenceScale)
            #if os(iOS)
            try Snapshot.assertMatches(image, named: state.snapshotFileName(isDark: scheme == .dark))
            #else
            #expect(image.height == Int(Self.size.height))
            #endif
            if Snapshot.isWritingShots {
                let still = try Snapshot.render(view, size: Self.size, scheme: scheme, scale: 2)
                let name = state.snapshotFileName(isDark: scheme == .dark).replacingOccurrences(of: ".png", with: ".jpg")
                try Snapshot.writeJPEG(still, to: Snapshot.currentShotsDirectory.appending(path: name))
            }
        }
    }

    /// Guards against a sheet whose rows silently fail to draw: the rendered rows must change the pixels.
    @Test func `rows are drawn, not just counted`() throws {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let withRows = fixture.inspection(patch: fixture.busiestPatch, level: .fine, isSample: false)
        #expect(!withRows.rows.isEmpty)
        let withoutRows = Inspection(patch: withRows.patch, gridSide: withRows.gridSide, level: .fine, rows: [], isSample: false)
        let full = try Snapshot.render(InspectorPanel(inspection: withRows), size: Self.size, scheme: .light, scale: 1)
        let empty = try Snapshot.render(InspectorPanel(inspection: withoutRows), size: Self.size, scheme: .light, scale: 1)
        // Instrument rows are text, crops, a mini-map and hairlines on the panel, not filled cards; the fixture's two
        // rows change about 4.8% of the panel, an undrawn row list none.
        let share = Snapshot.share(of: full, differingFrom: empty)
        #expect(share > 0.02, "rows changed \(share * 100)% of the panel")
    }

    @Test func `the empty fixture shows the Try Fine copy at Mid`() throws {
        let fixture = try LiveScreenSnapshotTests.fixture()
        let empty = try #require(fixture.emptyPatch)
        #expect(empty.level == .mid)
        #expect(fixture.inspection(patch: empty.patch, level: empty.level, isSample: false).rows.isEmpty)
    }
}
