import CoreGraphics
import Foundation
import LiveScopeCore
import Testing

struct InspectorTests {
    static let layout = FeatureStabilizerTests.layout

    @Test func `a tap maps through PatchGrid to that patch's slots`() throws {
        let recorded = try JSONDecoder().decode(RecordedAnalysis.self, from: Data(contentsOf: TestArtifacts.fixturesDirectory.appending(path: "frame-analysis.json")))
        let catalog = try FeatureCatalog.decode(from: Data(contentsOf: TestArtifacts.fixturesDirectory.appending(path: "StubCatalog/catalog.json")))
        let frame = try recorded.featureFrame()
        let grid = recorded.grid
        let square = CGRect(x: 0, y: 163, width: 402, height: 402)
        let patch = 5 * grid.side + 9
        let cell = grid.cellRect(ofPatch: patch, in: square)
        let tapped = try #require(grid.patchIndex(at: CGPoint(x: cell.midX, y: cell.midY), in: square))
        #expect(tapped == patch)

        let rows = InspectorRows.make(frame: frame, patch: tapped, level: .fine, catalog: catalog, showUnlabelled: true)
        // Every active slot of that patch, minus dead features (the random stub SAE has some that still fire).
        let expected = Set(frame.activations(atPatch: patch, level: .fine).map(\.feature).filter { !catalog.isDead($0) })
        #expect(Set(rows.map(\.feature)) == expected)
        #expect(!rows.isEmpty)
    }

    @Test func `rows are grouped by level and sorted by value over scale`() {
        let catalog = TestCatalog.make(layout: Self.layout, interim: true, overrides: [0: .init(scale: 4), 1: .init(scale: 1)])
        let frame = FeatureStabilizerTests.frame([0: 2, 1: 0.8, 5: 0.3, 9: 0.9, 10: 2])
        let rows = InspectorRows.make(frame: frame, patch: 0, level: .fine, catalog: catalog, showUnlabelled: false)
        #expect(rows.map(\.feature) == [1, 0, 5, 10, 9])
        #expect(zip(rows.map(\.strength), [0.8, 0.5, 0.3, 1, 0.9]).allSatisfy { abs($0 - $1) < 1e-6 })
        #expect(rows.allSatisfy { $0.name == "Feature #\($0.feature)" && !$0.isLabelShown })
    }

    @Test(arguments: [(MatryoshkaLevel.coarse, [0]), (.mid, [0, 5]), (.fine, [0, 5, 9])])
    func `the level filter is cumulative`(level: MatryoshkaLevel, features: [Int]) {
        let catalog = TestCatalog.make(layout: Self.layout, interim: true)
        let frame = FeatureStabilizerTests.frame([0: 1, 5: 1, 9: 1])
        #expect(InspectorRows.make(frame: frame, patch: 0, level: level, catalog: catalog, showUnlabelled: false).map(\.feature) == features)
    }

    @Test func `hidden labels appear only with Show unlabelled, with a hollow dot`() {
        let catalog = TestCatalog.make(layout: Self.layout, interim: false, overrides: [0: .init(labelShown: true, label: "dog fur")])
        let frame = FeatureStabilizerTests.frame([0: 1, 1: 1])
        #expect(InspectorRows.make(frame: frame, patch: 0, level: .fine, catalog: catalog, showUnlabelled: false).map(\.feature) == [0])
        let all = InspectorRows.make(frame: frame, patch: 0, level: .fine, catalog: catalog, showUnlabelled: true)
        #expect(all.map(\.isLabelShown) == [true, false])
        #expect(all.first?.name == "dog fur")
    }

    @Test func `empty copy suggests Fine below Fine`() {
        #expect(InspectorRows.emptyMessage(level: .mid) == "No feature is active on this patch at this level. Try Fine.")
        #expect(InspectorRows.emptyMessage(level: .fine) == "No feature is active on this patch.")
    }
}
