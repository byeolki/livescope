/// A contract violation; `description` is the reason text S1 `modelError` shows (04 section 1).
public enum ContractError: Error, Equatable, Sendable, CustomStringConvertible {
    case metadata(role: ModelRole, ModelMetadataError)
    case contractVersion(role: ModelRole, found: Int, expected: Int)
    case wrongRole(expected: ModelRole, found: ModelRole)
    case saeMismatch(role: ModelRole, found: String, encoder: String)
    case catalogMismatch(catalog: String, model: String)
    case catalogShape(String)
    case geometryMismatch(role: ModelRole, detail: String)
    case interface(role: ModelRole, detail: String)

    public var description: String {
        switch self {
        case .metadata(let role, let error): "\(role.rawValue): \(error)"
        case .contractVersion(let role, let found, let expected):
            "\(role.rawValue) model uses contract \(found), this app expects \(expected)"
        case .wrongRole(let expected, let found): "expected the \(expected.rawValue) model, found \(found.rawValue)"
        case .saeMismatch(let role, let found, let encoder):
            "\(role.rawValue) sae id \(found) does not match encoder \(encoder)"
        case .catalogMismatch(let catalog, let model): "catalog sae id \(catalog) does not match model \(model)"
        case .catalogShape(let detail): "catalog: \(detail)"
        case .geometryMismatch(let role, let detail): "\(role.rawValue) model \(detail)"
        case .interface(let role, let detail): "\(role.rawValue) model \(detail)"
        }
    }
}

/// The agreed geometry of a validated model set.
public struct ValidatedContract: Equatable, Sendable {
    public let saeID: String
    public let layer: Int
    public let grid: PatchGrid
    public let layout: SlotLayout
}

/// Cross-model metadata rules: one contract version, matching roles, one SAE id, one geometry.
public enum ContractCheck {
    /// - Throws: `ContractError` naming the first rule that fails.
    public static func validate(
        encoder: ModelMetadata, topk: ModelMetadata, tail: ModelMetadata?, catalog: FeatureCatalog?
    ) throws(ContractError) -> ValidatedContract {
        let pairs: [(ModelRole, ModelMetadata)] = [(.encoder, encoder), (.topk, topk)] + (tail.map { [(.tail, $0)] } ?? [])
        for (role, metadata) in pairs {
            guard metadata.contract == expectedContractVersion else {
                throw .contractVersion(role: role, found: metadata.contract, expected: expectedContractVersion)
            }
            guard metadata.role == role else { throw .wrongRole(expected: role, found: metadata.role) }
            guard metadata.saeID == encoder.saeID else {
                throw .saeMismatch(role: role, found: metadata.saeID, encoder: encoder.saeID)
            }
            guard metadata.inputSize == encoder.inputSize, metadata.layer == encoder.layer else {
                throw .geometryMismatch(role: role, detail: "has input \(metadata.inputSize) layer \(metadata.layer), encoder has input \(encoder.inputSize) layer \(encoder.layer)")
            }
            guard metadata.layout == encoder.layout else {
                throw .geometryMismatch(role: role, detail: "slot layout differs from the encoder's")
            }
        }
        if let catalog {
            guard catalog.saeID == encoder.saeID else { throw .catalogMismatch(catalog: catalog.saeID, model: encoder.saeID) }
            guard catalog.contract == expectedContractVersion else {
                throw .catalogShape("contract \(catalog.contract), this app expects \(expectedContractVersion)")
            }
            guard catalog.layer == encoder.layer else {
                throw .catalogShape("is for layer \(catalog.layer), the models read layer \(encoder.layer)")
            }
            guard catalog.groups == encoder.layout.groupSizes, catalog.slots == encoder.layout.slotsPerGroup else {
                throw .catalogShape("groups or slots differ from the models'")
            }
            guard catalog.features.count == encoder.layout.featureCount, catalog.dSae == encoder.layout.featureCount else {
                throw .catalogShape("has \(catalog.features.count) features, the models have \(encoder.layout.featureCount)")
            }
        }
        return ValidatedContract(saeID: encoder.saeID, layer: encoder.layer, grid: PatchGrid(inputSize: encoder.inputSize), layout: encoder.layout)
    }
}
