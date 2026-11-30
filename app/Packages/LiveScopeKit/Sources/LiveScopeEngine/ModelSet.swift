import CoreML
import Foundation
import LiveScopeCore

/// The encoder, top-k and tail models of one validated artifact set, loaded with their contract compute units.
public struct ModelSet: @unchecked Sendable {
    // MLModel is thread-safe for predictions but not annotated Sendable; the set is immutable after loading.
    public let encoder: MLModel
    public let topk: MLModel
    public let tail: MLModel
    public let catalogBundle: CatalogBundle
    public let contract: ValidatedContract

    public var catalog: FeatureCatalog { catalogBundle.catalog }

    public var residualWidth: Int { ModelContract.residualWidth }

    /// Loading steps shown by S1 `loadingModel` ("1 of 2: vision model").
    public enum Step: Int, Sendable, CaseIterable {
        case visionModel = 1
        case catalog = 2
    }

    /// Loads and validates the three compiled models and the catalog.
    /// - Parameters:
    ///   - progress: called before each step starts.
    ///   - computeUnits: per-role overrides for benchmarks; the app always uses the contract units (ADR-019).
    /// - Throws: `ContractError` for contract violations, or the Core ML / file error that stopped loading.
    public static func load(
        from urls: ModelURLs, computeUnits: [ModelRole: MLComputeUnits] = [:], progress: @Sendable (Step) -> Void = { _ in }
    ) async throws -> ModelSet {
        progress(.visionModel)
        async let encoder = load(urls.encoder, role: .encoder, units: computeUnits[.encoder])
        async let topk = load(urls.topk, role: .topk, units: computeUnits[.topk])
        async let tail = load(urls.tail, role: .tail, units: computeUnits[.tail])
        let models = try await (encoder, topk, tail)
        progress(.catalog)
        let bundle = try CatalogBundle.load(from: urls.catalogDirectory)
        return try validate(encoder: models.0, topk: models.1, tail: models.2, catalogBundle: bundle)
    }

    /// Validates already-loaded models against each other, the catalog and the contract interfaces.
    public static func validate(encoder: MLModel, topk: MLModel, tail: MLModel, catalogBundle: CatalogBundle) throws(ContractError) -> ModelSet {
        let contract = try ContractCheck.validate(
            encoder: try ModelContract.metadata(of: encoder, role: .encoder),
            topk: try ModelContract.metadata(of: topk, role: .topk),
            tail: try ModelContract.metadata(of: tail, role: .tail),
            catalog: catalogBundle.catalog
        )
        for (model, role) in [(encoder, ModelRole.encoder), (topk, .topk), (tail, .tail)] {
            try ModelContract.validateInterface(of: model, role: role, grid: contract.grid, layout: contract.layout)
        }
        return ModelSet(encoder: encoder, topk: topk, tail: tail, catalogBundle: catalogBundle, contract: contract)
    }

    static func load(_ url: URL, role: ModelRole, units: MLComputeUnits? = nil) async throws -> MLModel {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units ?? ModelComputeUnits.units(for: role)
        return try await MLModel.load(contentsOf: url, configuration: configuration)
    }
}
