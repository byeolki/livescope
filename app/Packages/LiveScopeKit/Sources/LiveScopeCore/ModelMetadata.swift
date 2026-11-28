import Foundation

/// Version of the model contract (docs/design/04-model-contract.md) this build expects.
public let expectedContractVersion = 1

/// The role a model plays in the contract.
public enum ModelRole: String, Sendable, CaseIterable {
    case encoder
    case topk
    case tail
}

/// Errors raised when a model's `userDefinedMetadata` does not satisfy the contract.
public enum ModelMetadataError: Error, Equatable, Sendable, CustomStringConvertible {
    case missingKey(String)
    case invalidValue(key: String, value: String)

    public var description: String {
        switch self {
        case .missingKey(let key): "model metadata is missing \(key)"
        case .invalidValue(let key, let value): "model metadata \(key) has an invalid value \"\(value)\""
        }
    }
}

/// The `livescope.*` metadata every contract model carries (04 section 1).
public struct ModelMetadata: Equatable, Sendable {
    public var contract: Int
    public var role: ModelRole
    public var saeID: String
    public var backbone: String
    public var layer: Int
    public var inputSize: Int
    public var layout: SlotLayout
    public var gitCommit: String?

    public init(
        contract: Int, role: ModelRole, saeID: String, backbone: String,
        layer: Int, inputSize: Int, layout: SlotLayout, gitCommit: String? = nil
    ) {
        self.contract = contract
        self.role = role
        self.saeID = saeID
        self.backbone = backbone
        self.layer = layer
        self.inputSize = inputSize
        self.layout = layout
        self.gitCommit = gitCommit
    }

    /// Parses the raw `userDefinedMetadata` dictionary of a Core ML model.
    /// - Throws: `ModelMetadataError` when a required key is absent or malformed.
    public init(userDefined values: [String: String]) throws(ModelMetadataError) {
        func value(_ key: String) throws(ModelMetadataError) -> String {
            guard let raw = values["livescope.\(key)"] else { throw .missingKey("livescope.\(key)") }
            return raw.trimmingCharacters(in: .whitespaces)
        }
        func integer(_ key: String) throws(ModelMetadataError) -> Int {
            let raw = try value(key)
            guard let parsed = Int(raw) else { throw .invalidValue(key: "livescope.\(key)", value: raw) }
            return parsed
        }
        func integers(_ key: String) throws(ModelMetadataError) -> [Int] {
            let raw = try value(key)
            let parts = raw.split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else {
                throw .invalidValue(key: "livescope.\(key)", value: raw)
            }
            return parts.compactMap { $0 }
        }

        let roleRaw = try value("role")
        guard let role = ModelRole(rawValue: roleRaw) else { throw .invalidValue(key: "livescope.role", value: roleRaw) }
        let groups = try integers("groups")
        let slots = try integers("slots")
        guard let layout = SlotLayout(groupSizes: groups, slotsPerGroup: slots) else {
            throw .invalidValue(key: "livescope.slots", value: try value("slots"))
        }
        let inputSize = try integer("input_size")
        guard inputSize > 0, inputSize % PatchGrid.patchSize == 0 else {
            throw .invalidValue(key: "livescope.input_size", value: String(inputSize))
        }
        self.init(
            contract: try integer("contract"),
            role: role,
            saeID: try value("sae_id"),
            backbone: try value("backbone"),
            layer: try integer("layer"),
            inputSize: inputSize,
            layout: layout,
            gitCommit: values["livescope.git"]
        )
    }
}
