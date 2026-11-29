import LiveScopeCore
import LiveScopeRender
@testable import LiveScopeUI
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
}
