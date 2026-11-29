import CoreGraphics
import Foundation
import LiveScopeCore
import LiveScopeUI
import SwiftUI
import Testing

/// S3 and S4 sheet content rendered directly (07 section 1), light and dark, from the stub fixture catalog.
@MainActor
struct BrowserDetailSnapshotTests {
    static let catalogDirectory = Snapshot.fixturesDirectory.appending(path: "StubCatalog")

    static func bundle(denseFeature: Int? = nil) throws -> CatalogBundle {
        let bundle = try CatalogBundle.load(from: catalogDirectory)
        guard let denseFeature else { return bundle }
        // The stub has no dense feature; mark one to show S4 `dense`.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bundle.catalog)) as! [String: Any]
        var features = json["features"] as! [[String: Any]]
        features[denseFeature]["dense"] = true
        json["features"] = features
        let catalog = try FeatureCatalog.decode(from: JSONSerialization.data(withJSONObject: json))
        let thumbs = try Data(contentsOf: catalogDirectory.appending(path: "thumbs.bin"))
        return CatalogBundle(catalog: catalog, thumbs: thumbs, attributions: bundle.attributions, classes: bundle.classes)
    }

    static func browser(_ state: ScreenState, bundle: CatalogBundle) -> some View {
        let images = CatalogImages(bundle: bundle)
        let query = state == .browserNoResults ? "zebra" : ""
        let rows = FeatureBrowser.rows(catalog: bundle.catalog, query: query, filter: .all, showUnlabelled: false)
        return FeatureBrowserLayout(filter: .all, showUnlabelled: false, isUnlabelledForced: false, showsControls: state != .browserCatalogMissing) {
            SearchFieldFrame {
                Text(query.isEmpty ? "Search labels" : query)
                    .foreground(query.isEmpty ? Palette.secondaryText : Palette.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } results: {
            switch state {
            case .browserCatalogMissing:
                BrowserMessage(title: "The model could not be loaded", detail: "This build of LiveScope is missing its feature catalog. Reinstall the app.")
            case .browserNoResults:
                BrowserMessage(title: FeatureBrowser.noResultsMessage(query: query), action: (title: "Clear search", run: {}))
            default:
                VStack(spacing: 0) {
                    ForEach(rows) { row in BrowserRowView(row: row, thumbnail: images.thumbnail(feature: row.feature)) }
                }
            }
        }
    }

    @Test(arguments: [ScreenState.browserDefault, .browserNoResults, .browserCatalogMissing])
    func `S3 state matches its reference in light and dark`(state: ScreenState) throws {
        let bundle = try Self.bundle()
        if state == .browserDefault {
            #expect(!FeatureBrowser.rows(catalog: bundle.catalog, query: "", filter: .all, showUnlabelled: false).isEmpty)
        }
        try Self.check(Self.browser(state, bundle: bundle), state: state)
    }

    @Test(arguments: [ScreenState.featureDetailDefault, .featureDetailUnlabelled, .featureDetailDense])
    func `S4 state matches its reference in light and dark`(state: ScreenState) throws {
        let plain = try Self.bundle()
        let labelled = try #require(plain.catalog.features.first { $0.labelShown }).id
        let unlabelled = try #require(plain.catalog.features.first { !$0.labelShown && $0.frequency > 0 && !$0.thumbs.isEmpty }?.id
            ?? plain.catalog.features.first { !$0.labelShown && $0.frequency > 0 }?.id)
        let bundle = state == .featureDetailDense ? try Self.bundle(denseFeature: labelled) : plain
        let feature = state == .featureDetailUnlabelled ? unlabelled : labelled
        let detail = FeatureDetail(feature: feature, catalog: bundle.catalog, images: CatalogImages(bundle: bundle))
        #expect(detail.screenState == state)
        try Self.check(FeatureDetailView(detail: detail), state: state)
    }

    static func check(_ view: some View, state: ScreenState) throws {
        for scheme in [ColorScheme.light, .dark] {
            let image = try Snapshot.render(view, size: Snapshot.phoneSize, scheme: scheme, scale: LiveScreenSnapshotTests.referenceScale)
            #if os(iOS)
            try Snapshot.assertMatches(image, named: state.snapshotFileName(isDark: scheme == .dark))
            #else
            #expect(image.width == Int(Snapshot.phoneSize.width))
            #endif
            if Snapshot.isWritingShots {
                let still = try Snapshot.render(view, size: Snapshot.phoneSize, scheme: scheme, scale: 2)
                let name = state.snapshotFileName(isDark: scheme == .dark).replacingOccurrences(of: ".png", with: ".jpg")
                try Snapshot.writeJPEG(still, to: Snapshot.currentShotsDirectory.appending(path: name))
            }
        }
    }

    /// The browser draws its rows (a rasterisation guard like the inspector's).
    @Test func `browser rows are drawn, not just counted`() throws {
        let bundle = try Self.bundle()
        let full = try Snapshot.render(Self.browser(.browserDefault, bundle: bundle), size: Snapshot.phoneSize, scheme: .light, scale: 1)
        let empty = try Snapshot.render(Self.browser(.browserNoResults, bundle: bundle), size: Snapshot.phoneSize, scheme: .light, scale: 1)
        #expect(Snapshot.share(of: full, differingFrom: empty) > 0.05)
    }
}
