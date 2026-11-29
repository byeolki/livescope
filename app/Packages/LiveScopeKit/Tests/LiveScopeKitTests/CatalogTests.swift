import Foundation
import LiveScopeCore
import Testing

struct CatalogTests {
    static let catalogDirectory = TestArtifacts.fixturesDirectory.appending(path: "StubCatalog")
    static let ownerFixtures = TestArtifacts.appDirectory.appending(path: "../ml/tests/fixtures/owner-photos/expected.tsv").standardizedFileURL

    let catalog: FeatureCatalog

    init() throws {
        catalog = try FeatureCatalog.decode(from: Data(contentsOf: Self.catalogDirectory.appending(path: "catalog.json")))
    }

    /// The committed fixture is the contract-1 stub; its geometry is read from its own fields, like any catalog.
    @Test func `fixture catalog decodes with a consistent geometry`() throws {
        let layout = try #require(SlotLayout(groupSizes: catalog.groups, slotsPerGroup: catalog.slots))
        #expect(catalog.features.count == catalog.dSae && catalog.dSae == layout.featureCount)
        #expect(catalog.interim == false)
        #expect(catalog.features.allSatisfy { $0.group == layout.group(ofFeature: $0.id) })
    }

    @Test func `fixture bundle passes every tier, offset, JPEG and credit rule`() throws {
        let bundle = try CatalogBundle.load(from: Self.catalogDirectory)
        #expect(bundle.problems().isEmpty, "\(bundle.problems().prefix(5))")
        #expect(bundle.classes.count == 1000)
    }

    @Test func `thumbnails are read by offset with their credit`() throws {
        let bundle = try CatalogBundle.load(from: Self.catalogDirectory)
        let shown = try #require(catalog.features.first { $0.labelShown })
        let data = try #require(bundle.thumbnailData(feature: shown.id, index: 0))
        #expect(data.count == shown.thumbs[0].length)
        #expect(data.prefix(2) == Data([0xFF, 0xD8]))
        #expect(bundle.attribution(feature: shown.id, index: 0) != nil)
        #expect(bundle.thumbnailData(feature: shown.id, index: shown.thumbs.count) == nil)
    }

    @Test func `a missing file is named`() throws {
        let empty = FileManager.default.temporaryDirectory.appending(path: "livescope-empty-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        #expect(throws: CatalogBundle.LoadError.missingFile("catalog.json")) { try CatalogBundle.load(from: empty) }
    }

    @Test func `a tier violation is reported`() {
        let layout = SlotLayout(groupSizes: [4, 8], slotsPerGroup: [2, 2])!
        let good = TestCatalog.make(layout: layout, interim: false)
        let thumbs = Data((0..<80).map { $0 % 10 == 0 ? 0xFF : $0 % 10 == 1 ? 0xD8 : 0 })
        let attribution = CatalogBundle.Attribution(imageID: "a", author: "", authorURL: "", originalURL: "", license: "CC BY 2.0")
        #expect(CatalogBundle(catalog: good, thumbs: thumbs, attributions: [attribution], classes: Array(repeating: "x", count: 1000)).problems().isEmpty)
        let shown = TestCatalog.make(layout: layout, interim: false, overrides: [3: .init(labelShown: true)])
        let broken = FeatureCatalog(copying: shown, replacingThumbsOf: 3, with: Array(shown.features[3].thumbs.prefix(1)))
        let problems = CatalogBundle(catalog: broken, thumbs: thumbs, attributions: [attribution], classes: Array(repeating: "x", count: 1000)).problems()
        #expect(problems == ["feature 3 has 1 thumbnails, its tier expects 4"])
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: CatalogTests.ownerFixtures.path), "no labelled owner fixtures yet (ADR-040)"))
    func `named top-1 on the owner fixtures`() {
        // Runs the tail once the owner's photos and expected.tsv are committed by livescope-ml (w1-ml T9a).
        Issue.record("owner fixtures exist; wire the named top-1 check (w2-app)")
    }

    @Test func `recorded analysis round-trips its frame and columns`() throws {
        let recorded = try JSONDecoder().decode(RecordedAnalysis.self, from: Data(contentsOf: TestArtifacts.fixturesDirectory.appending(path: "frame-analysis.json")))
        #expect(recorded.saeID == catalog.saeID)
        let frame = try recorded.featureFrame()
        #expect(frame.indices == recorded.indices)
        let spotlight = try #require(recorded.column(recorded.spotlightFeature))
        #expect(spotlight.values.count == recorded.grid.patchCount)
        for patch in 0..<frame.patchCount {
            for activation in frame.activations(atPatch: patch, level: .fine) where activation.feature == recorded.spotlightFeature {
                #expect(spotlight.values[patch] == activation.value)
            }
        }
    }
}
