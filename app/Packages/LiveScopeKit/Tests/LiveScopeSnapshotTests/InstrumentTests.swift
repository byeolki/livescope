import Foundation
import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender
@testable import LiveScopeUI
import SwiftUI
import Testing

struct InstrumentTests {
    @Test func `the Spotlight callout pins to the strongest patch with its value, and is absent when nothing fires`() {
        var values = [Float](repeating: 0.3, count: 256)
        values[37] = 2.4
        let spotlight = SpotlightOverlay(column: FeatureColumn(feature: 5, values: values), scale: 3, side: 16)
        let callout = SpotlightCallout(spotlight: spotlight, label: "dog nose")
        #expect(callout == SpotlightCallout(patch: 37, label: "dog nose", value: 0.8))
        #expect(callout?.valueText == "0.80")
        let silent = SpotlightOverlay(column: FeatureColumn(feature: 5, values: [Float](repeating: 0, count: 256)), scale: 3, side: 16)
        #expect(SpotlightCallout(spotlight: silent, label: "dog nose") == nil)
        #expect(SpotlightCallout(spotlight: nil, label: "dog nose") == nil)
    }

    @Test func `the level scale prints each level's dictionary size`() {
        #expect(MatryoshkaLevel.allCases.map(\.dictionarySize) == ["512", "2K", "8K"])
        #expect(MatryoshkaLevel.allCases.map(\.dictionaryCount) == [512, 2048, 8192], "contract 2 groups")
    }

    @Test func `a missing model is named in words, not as a Core ML file path`() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "model-urls-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appending(path: "FeatureCatalog"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["LiveScopeTopK.mlmodelc", "LiveScopeTail.mlmodelc"] {
            try FileManager.default.createDirectory(at: root.appending(path: name), withIntermediateDirectories: true)
        }
        let urls = ModelURLs(bundleResources: root)
        let reason = ModelLoadFailure.reason(for: CocoaError(.fileNoSuchFile), urls: urls)
        #expect(reason == "This build of LiveScope is missing its vision model. Reinstall the app.")
        try FileManager.default.createDirectory(at: urls.encoder, withIntermediateDirectories: true)
        #expect(!ModelLoadFailure.reason(for: CocoaError(.fileNoSuchFile), urls: urls).contains("missing its"))
    }

    @MainActor
    @Test func `the S5 panel keeps its height when the readout arrives`() throws {
        func height(_ readout: CausalContent.Readout) throws -> Int {
            let content = CausalContent(feature: 1, featureName: "dog nose", mode: .frozen, control: .matched(2), readout: readout)
            let renderer = ImageRenderer(content: CausalPanel(content: content).frame(width: 370))
            renderer.proposedSize = ProposedViewSize(width: 370, height: nil)
            return try #require(renderer.cgImage).height
        }
        let ready = CausalContent.Readout.ready(classes: ["boxer", "pug", "beagle"], rows: [[0.5, 0.3, 0.1], [0.4, 0.3, 0.1], [0.5, 0.3, 0.1]])
        #expect(try height(.computing) == height(ready))
    }
}
