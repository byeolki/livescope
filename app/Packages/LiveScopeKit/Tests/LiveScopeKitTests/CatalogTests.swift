import Foundation
import LiveScopeCore
import Testing

struct CatalogTests {
    static let catalogDirectory = TestArtifacts.fixturesDirectory.appending(path: "FeatureCatalog")
    static let ownerFixtures = TestArtifacts.appDirectory.appending(path: "../ml/tests/fixtures/owner-photos/expected.tsv").standardizedFileURL

    let catalog: FeatureCatalog

    init() throws {
        catalog = try FeatureCatalog.decode(from: Data(contentsOf: Self.catalogDirectory.appending(path: "catalog.json")))
    }

    @Test func `fixture catalog decodes with contract 1 geometry`() {
        #expect(catalog.contract == 1)
        #expect(catalog.features.count == catalog.dSae)
        #expect(catalog.groups == [512, 2048, 8192] && catalog.slots == [8, 8, 16])
        #expect(catalog.interim == false)
        #expect(catalog.features.allSatisfy { $0.group == SlotLayout.contractV1.group(ofFeature: $0.id) })
    }

    @Test func `thumbnail counts follow thumbTiers`() {
        for feature in catalog.features {
            let isDead = feature.frequency == 0
            let expected = isDead ? 0 : feature.labelShown ? catalog.thumbTiers.shown : catalog.thumbTiers.other
            #expect(feature.thumbs.count == expected, "feature \(feature.id)")
        }
    }

    @Test func `thumbnail offsets point at JPEG data`() throws {
        let thumbs = try Data(contentsOf: Self.catalogDirectory.appending(path: "thumbs.bin"))
        let attributions = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.catalogDirectory.appending(path: "attributions.json"))) as? [Any]
        for thumb in catalog.features.flatMap(\.thumbs) {
            #expect(thumb.offset + thumb.length <= thumbs.count)
            #expect(thumbs[thumb.offset] == 0xFF && thumbs[thumb.offset + 1] == 0xD8, "offset \(thumb.offset) is not a JPEG")
            #expect(thumb.attribution < (attributions?.count ?? 0))
        }
    }

    @Test func `classes list has 1000 names`() throws {
        let classes = try JSONDecoder().decode([String].self, from: Data(contentsOf: Self.catalogDirectory.appending(path: "classes.json")))
        #expect(classes.count == 1000)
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
