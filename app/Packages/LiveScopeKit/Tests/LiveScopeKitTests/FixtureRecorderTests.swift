import Foundation
import LiveScopeCore
import LiveScopeEngine
import Testing

/// Regenerates `app/Fixtures/` from the stub set. Opt-in: `LIVESCOPE_RECORD_FIXTURES=1 swift test --filter FixtureRecorder`.
@Suite(.enabled(if: TestArtifacts.isPresent && ProcessInfo.processInfo.environment["LIVESCOPE_RECORD_FIXTURES"] == "1", "set LIVESCOPE_RECORD_FIXTURES=1 to record"))
struct FixtureRecorderTests {
    @Test func `record the fixture frame analysis and catalog copy`() async throws {
        let models = try await TestArtifacts.modelSet()
        let frameURL = TestArtifacts.root.appending(path: "fixtures/frame.jpg")
        let input = try Preprocessor(outputSide: models.contract.grid.inputSize).process(PixelBuffers.load(frameURL))
        let analysis = try await FrameAnalyzer(models: models).analyse(input)
        let catalog = models.catalog

        let eligible = analysis.featureMax.indices.filter { !catalog.features[$0].dense }
        let spotlight = try #require(eligible.max { analysis.featureMax[$0] < analysis.featureMax[$1] })
        let strongest = eligible.sorted { analysis.featureMax[$0] > analysis.featureMax[$1] }.prefix(8)
        let labelled = catalog.features.filter(\.labelShown).map(\.id)
        let features = Array(Set([spotlight] + strongest + labelled)).sorted()
        let recorded = RecordedAnalysis(
            saeID: models.contract.saeID, inputSize: models.contract.grid.inputSize, frame: analysis.frame,
            spotlightFeature: spotlight, columns: features.map(analysis.column))

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let fixtures = TestArtifacts.fixturesDirectory
        let catalogFixtures = fixtures.appending(path: "FeatureCatalog")
        try FileManager.default.createDirectory(at: catalogFixtures, withIntermediateDirectories: true)
        try encoder.encode(recorded).write(to: fixtures.appending(path: "frame-analysis.json"))
        for name in ["catalog.json", "thumbs.bin", "classes.json", "attributions.json"] {
            let target = catalogFixtures.appending(path: name)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: TestArtifacts.root.appending(path: "FeatureCatalog/\(name)"), to: target)
        }
        let frameTarget = fixtures.appending(path: "frame.jpg")
        try? FileManager.default.removeItem(at: frameTarget)
        try FileManager.default.copyItem(at: frameURL, to: frameTarget)
        print("recorded spotlight feature \(spotlight) (featureMax \(analysis.featureMax[spotlight])), \(features.count) columns")
    }
}
