import Foundation
import LiveScopeCore
import Testing

struct ContractCheckTests {
    func metadata(_ role: ModelRole, sae: String = "9c1b2e7f40aa", contract: Int = expectedContractVersion, inputSize: Int = 224) -> ModelMetadata {
        ModelMetadata(contract: contract, role: role, saeID: sae, backbone: "dinov2_vits14_reg", layer: 10, inputSize: inputSize, layout: .contract2)
    }

    func catalog(sae: String) throws -> FeatureCatalog {
        TestCatalog.make(layout: .contract2, interim: true, saeID: sae)
    }

    @Test func `matching set validates with the encoder's geometry`() throws {
        let contract = try ContractCheck.validate(encoder: metadata(.encoder), topk: metadata(.topk), tail: metadata(.tail), catalog: catalog(sae: "9c1b2e7f40aa"))
        #expect(contract.grid.side == 16)
        #expect(contract.saeID == "9c1b2e7f40aa")
    }

    @Test func `catalog mismatch reason names both ids`() throws {
        let error = #expect(throws: ContractError.self) {
            try ContractCheck.validate(encoder: metadata(.encoder), topk: metadata(.topk), tail: nil, catalog: try catalog(sae: "3f2a77d01b9c"))
        }
        #expect(error?.description == "catalog sae id 3f2a77d01b9c does not match model 9c1b2e7f40aa")
    }

    @Test func `models from different SAEs are refused`() {
        #expect(throws: ContractError.saeMismatch(role: .tail, found: "other", encoder: "9c1b2e7f40aa")) {
            try ContractCheck.validate(encoder: metadata(.encoder), topk: metadata(.topk), tail: metadata(.tail, sae: "other"), catalog: nil)
        }
    }

    @Test func `another contract version is refused`() {
        // A stale contract-1 top-k model (8/8/16 slots) next to contract-2 models.
        #expect(throws: ContractError.contractVersion(role: .topk, found: 1, expected: 2)) {
            try ContractCheck.validate(encoder: metadata(.encoder), topk: metadata(.topk, contract: 1), tail: nil, catalog: nil)
        }
    }

    @Test func `swapped roles are refused`() {
        #expect(throws: ContractError.wrongRole(expected: .topk, found: .tail)) {
            try ContractCheck.validate(encoder: metadata(.encoder), topk: metadata(.tail), tail: nil, catalog: nil)
        }
    }

    @Test func `mixed input sizes are refused`() {
        #expect(throws: ContractError.self) {
            try ContractCheck.validate(encoder: metadata(.encoder, inputSize: 196), topk: metadata(.topk), tail: nil, catalog: nil)
        }
    }

    @Test func `catalog display names fall back to the feature id`() throws {
        let feature = try catalog(sae: "x").features[17]
        #expect(feature.displayName(isInterim: true) == "Feature #17")
    }
}
