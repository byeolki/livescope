import Foundation
import LiveScopeCore
import Testing

struct ContractCheckTests {
    func metadata(_ role: ModelRole, sae: String = "9c1b2e7f40aa", contract: Int = 1, inputSize: Int = 224) -> ModelMetadata {
        ModelMetadata(contract: contract, role: role, saeID: sae, backbone: "dinov2_vits14_reg", layer: 10, inputSize: inputSize, layout: .contractV1)
    }

    func catalog(sae: String) throws -> FeatureCatalog {
        let json = """
        {"contract":1,"saeId":"\(sae)","dSae":8192,"groups":[512,2048,8192],"slots":[8,8,16],"layer":10,"interim":true,
         "thumbTiers":{"shown":4,"other":2},"features":[\((0..<8192).map { id in
            "{\"id\":\(id),\"group\":\(id < 512 ? 0 : id < 2048 ? 1 : 2),\"label\":\"\",\"labelSource\":\"none\",\"labelShown\":false,\"frequency\":0,\"scale\":1,\"dense\":false,\"thumbs\":[]}"
         }.joined(separator: ","))]}
        """
        return try FeatureCatalog.decode(from: Data(json.utf8))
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
        #expect(throws: ContractError.contractVersion(role: .topk, found: 2, expected: 1)) {
            try ContractCheck.validate(encoder: metadata(.encoder), topk: metadata(.topk, contract: 2), tail: nil, catalog: nil)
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
