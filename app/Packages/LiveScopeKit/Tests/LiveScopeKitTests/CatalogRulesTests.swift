import Foundation
import LiveScopeCore
import Testing

struct CatalogRulesTests {
    let layout = SlotLayout(groupSizes: [4, 8, 16], slotsPerGroup: [2, 2, 4])!

    @Test func `interim catalog makes every live, non-dense feature eligible as Feature #id`() {
        let catalog = TestCatalog.make(layout: layout, interim: true, overrides: [1: .init(dense: true), 2: .init(frequency: 0)])
        let eligible = (0..<layout.featureCount).filter { catalog.isEligible($0, showUnlabelled: false) }
        #expect(eligible == [0] + Array(3..<16))
        #expect(eligible.allSatisfy { catalog.features[$0].displayName(isInterim: true) == "Feature #\($0)" })
    }

    @Test func `labelled catalog shows only shown labels unless Show unlabelled is on`() {
        let catalog = TestCatalog.make(layout: layout, interim: false, overrides: [5: .init(labelShown: true, label: "dog fur"), 6: .init(labelShown: true, dense: true)])
        #expect((0..<layout.featureCount).filter { catalog.isEligible($0, showUnlabelled: false) } == [5])
        #expect(!catalog.isEligible(6, showUnlabelled: true))
        #expect((0..<layout.featureCount).filter { catalog.isEligible($0, showUnlabelled: true) }.count == layout.featureCount - 1)
        #expect(catalog.features[5].displayName(isInterim: false) == "dog fur")
    }

    @Test func `tier counts follow thumbTiers with zero for dead features`() {
        let catalog = TestCatalog.make(layout: layout, interim: false, overrides: [0: .init(labelShown: true), 1: .init(frequency: 0)])
        #expect(catalog.expectedThumbnailCount(for: 0) == 4)
        #expect(catalog.expectedThumbnailCount(for: 1) == 0)
        #expect(catalog.expectedThumbnailCount(for: 2) == 2)
    }

    @Test func `catalog for another layer is refused`() {
        let catalog = TestCatalog.make(layout: .contract2, interim: true, saeID: "s")
        let metadata = { (role: ModelRole) in
            ModelMetadata(contract: expectedContractVersion, role: role, saeID: "s", backbone: "dinov2_vits14_reg", layer: 11, inputSize: 224, layout: .contract2)
        }
        #expect(throws: ContractError.catalogShape("is for layer 10, the models read layer 11")) {
            try ContractCheck.validate(encoder: metadata(.encoder), topk: metadata(.topk), tail: nil, catalog: catalog)
        }
    }
}

/// The stub's interim catalog as installed by `scripts/fetch-artifacts.sh --stub-interim`.
@Suite(.enabled(if: InterimArtifacts.isInstalled, "install a contract-2 interim catalog (scripts/fetch-artifacts.sh --stub-interim)"))
struct InterimCatalogBundleTests {
    @Test func `stub interim bundle loads and follows every bundle rule`() throws {
        let bundle = try CatalogBundle.load(from: InterimArtifacts.directory)
        #expect(bundle.catalog.interim)
        #expect(bundle.problems().isEmpty, "\(bundle.problems().prefix(5))")
        let live = (0..<bundle.catalog.dSae).filter { bundle.catalog.isEligible($0, showUnlabelled: false) }
        #expect(live.count == bundle.catalog.features.count { !$0.dense && $0.frequency > 0 })
        let first = try #require(live.first)
        #expect(bundle.thumbnailData(feature: first, index: bundle.catalog.thumbTiers.other - 1) != nil)
    }
}

enum InterimArtifacts {
    static let directory = TestArtifacts.root.appending(path: "FeatureCatalog")
    static var isInstalled: Bool {
        guard let data = try? Data(contentsOf: directory.appending(path: "catalog.json")),
              let catalog = try? FeatureCatalog.decode(from: data) else { return false }
        return catalog.interim && catalog.contract == expectedContractVersion
    }
}
