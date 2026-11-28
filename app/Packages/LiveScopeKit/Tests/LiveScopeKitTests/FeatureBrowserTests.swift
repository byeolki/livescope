import LiveScopeCore
import Testing

struct FeatureBrowserTests {
    static let layout = FeatureStabilizerTests.layout

    func catalog(interim: Bool = false) -> FeatureCatalog {
        TestCatalog.make(layout: Self.layout, interim: interim, overrides: [
            0: .init(labelShown: true, frequency: 0.2, label: "dog fur"),
            5: .init(labelShown: true, frequency: 0.03, label: "Striped fabric"),
            9: .init(labelShown: true, dense: true, frequency: 0.9, label: "sky"),
            10: .init(frequency: 0, label: ""),
            12: .init(frequency: 0.004),
        ])
    }

    @Test func `shown labels only, most frequent first, dead excluded`() {
        let rows = FeatureBrowser.rows(catalog: catalog(), query: "", filter: .all, showUnlabelled: false)
        #expect(rows.map(\.feature) == [9, 0, 5])
        #expect(rows.map(\.frequencyText) == ["in 90% of patches", "in 20% of patches", "in 3% of patches"])
    }

    @Test func `search is a case-insensitive substring of the label, or an id`() {
        #expect(FeatureBrowser.rows(catalog: catalog(), query: "FABRIC", filter: .all, showUnlabelled: false).map(\.feature) == [5])
        #expect(FeatureBrowser.rows(catalog: catalog(), query: "#12", filter: .all, showUnlabelled: true).map(\.feature) == [12])
        #expect(FeatureBrowser.rows(catalog: catalog(), query: "zebra", filter: .all, showUnlabelled: true).isEmpty)
        #expect(FeatureBrowser.noResultsMessage(query: "zebra") == "No feature matches 'zebra'.")
    }

    @Test func `level filter picks one group`() {
        let rows = FeatureBrowser.rows(catalog: catalog(), query: "", filter: .level(.mid), showUnlabelled: false)
        #expect(rows.map(\.feature) == [5])
        #expect(rows.allSatisfy { $0.level == .mid })
    }

    @Test func `Show unlabelled adds hidden labels as Feature #id, and interim forces it`() {
        let shown = FeatureBrowser.rows(catalog: catalog(), query: "", filter: .all, showUnlabelled: true)
        #expect(shown.count == Self.layout.featureCount - 1)
        #expect(shown.first { $0.feature == 12 }?.name == "Feature #12")
        #expect(shown.first { $0.feature == 12 }?.frequencyText == "in under 1% of patches")
        let interim = FeatureBrowser.rows(catalog: catalog(interim: true), query: "", filter: .all, showUnlabelled: false)
        #expect(interim.count == shown.count)
        #expect(interim.allSatisfy { !$0.isLabelShown })
    }

    @Test func `detail confidence copy comes from the 1/32 grid`() {
        let catalog = TestCatalog.make(layout: Self.layout, interim: false, overrides: [0: .init(labelShown: true, label: "dog fur")])
        let feature = FeatureCatalog(copying: catalog, settingConfidenceOf: 0, to: 30.0 / 32).features[0]
        #expect(FeatureDetailCopy.confidence(for: feature) == "Label checked on 16 held-out examples and 16 look-alikes: 94% right")
        #expect(FeatureDetailCopy.confidence(for: catalog.features[1]) == nil)
        #expect(FeatureDetailCopy.cropLimit(for: feature, catalog: catalog) == 4)
        #expect(FeatureDetailCopy.cropLimit(for: catalog.features[1], catalog: catalog) == 2)
    }
}
