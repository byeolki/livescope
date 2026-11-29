import CoreML
import LiveScopeCore

/// The three compiled models of one artifact set, as URLs the app target resolves from its bundle.
public struct ModelURLs: Sendable, Equatable {
    public var encoder: URL
    public var topk: URL
    public var tail: URL
    public var catalogDirectory: URL

    public init(encoder: URL, topk: URL, tail: URL, catalogDirectory: URL) {
        self.encoder = encoder
        self.topk = topk
        self.tail = tail
        self.catalogDirectory = catalogDirectory
    }

    /// The standard layout inside an app bundle's resources.
    public init(bundleResources root: URL) {
        self.init(
            encoder: root.appending(path: "LiveScopeEncoder.mlmodelc"),
            topk: root.appending(path: "LiveScopeTopK.mlmodelc"),
            tail: root.appending(path: "LiveScopeTail.mlmodelc"),
            catalogDirectory: root.appending(path: "FeatureCatalog")
        )
    }
}

/// Fixed compute units per model (ADR-019): never GPU for a model containing top-k.
public enum ModelComputeUnits {
    public static func units(for role: ModelRole) -> MLComputeUnits {
        switch role {
        case .encoder, .tail: .cpuAndNeuralEngine
        case .topk: .cpuOnly
        }
    }
}

/// Checks a loaded model's interface against contract 1 (04 sections 2 and 3).
public enum ModelContract {
    /// Residual channels: DINOv2 ViT-S/14's embedding width (04 section 2.1).
    public static let residualWidth = 384
    /// CLS plus 4 register tokens before the patch tokens (04 section 2.1).
    public static let nonPatchTokens = 5

    public static func metadata(of model: MLModel, role: ModelRole) throws(ContractError) -> ModelMetadata {
        let raw = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String] ?? [:]
        do {
            return try ModelMetadata(userDefined: raw)
        } catch {
            throw .metadata(role: role, error)
        }
    }

    /// Validates names, shapes and dtypes of every contract input and output.
    public static func validateInterface(of model: MLModel, role: ModelRole, grid: PatchGrid, layout: SlotLayout) throws(ContractError) {
        let description = model.modelDescription
        let patches = grid.patchCount
        let features = layout.featureCount
        let tokens = patches + nonPatchTokens
        switch role {
        case .encoder:
            try expectImage(description.inputDescriptionsByName["image"], side: grid.inputSize, role: role)
            try expectArray(description.outputDescriptionsByName, "z", [1, patches, features], .float16, role)
            for name in ["featureMax", "featureSum", "featureCount"] {
                try expectArray(description.outputDescriptionsByName, name, [1, features], .float16, role)
            }
            try expectArray(description.outputDescriptionsByName, "residual", [1, tokens, residualWidth], .float16, role)
        case .topk:
            try expectArray(description.inputDescriptionsByName, "z", [1, patches, features], .float16, role)
            for (group, slots) in layout.slotsPerGroup.enumerated() {
                try expectArray(description.outputDescriptionsByName, "indices_g\(group)", [1, patches, slots], .int32, role)
            }
            try expectArray(description.outputDescriptionsByName, "values", [1, patches, layout.slotsPerPatch], .float16, role)
        case .tail:
            try expectArray(description.inputDescriptionsByName, "residual", [3, tokens, residualWidth], .float16, role)
            try expectArray(description.outputDescriptionsByName, "logits", [3, 1000], .float16, role)
        }
    }

    private static func expectImage(_ feature: MLFeatureDescription?, side: Int, role: ModelRole) throws(ContractError) {
        guard let feature, feature.type == .image, let constraint = feature.imageConstraint else {
            throw .interface(role: role, detail: "has no image input \"image\"")
        }
        guard constraint.pixelsWide == side, constraint.pixelsHigh == side else {
            throw .interface(role: role, detail: "image input is \(constraint.pixelsWide)x\(constraint.pixelsHigh), expected \(side)x\(side)")
        }
    }

    private static func expectArray(
        _ features: [String: MLFeatureDescription], _ name: String, _ shape: [Int], _ dataType: MLMultiArrayDataType, _ role: ModelRole
    ) throws(ContractError) {
        guard let feature = features[name], feature.type == .multiArray, let constraint = feature.multiArrayConstraint else {
            throw .interface(role: role, detail: "has no multi-array \"\(name)\"")
        }
        let actual = constraint.shape.map(\.intValue)
        guard actual == shape else {
            throw .interface(role: role, detail: "\(name) has shape \(actual), expected \(shape)")
        }
        guard constraint.dataType == dataType else {
            throw .interface(role: role, detail: "\(name) has data type \(constraint.dataType.rawValue), expected \(dataType.rawValue)")
        }
    }
}
