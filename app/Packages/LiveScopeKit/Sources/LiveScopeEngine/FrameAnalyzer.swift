import CoreML
import CoreVideo
import Foundation
import LiveScopeCore

/// One analysed frame: decoded slots, per-feature reductions and the live `z` it came from.
///
/// `z` stays alive as long as the analysis does, so any feature's exact column can be read on demand while the
/// frame is shown or frozen (04 section 2.3). It is never copied whole.
public final class FrameAnalysis: @unchecked Sendable {
    // Immutable after init; MLMultiArray is only read.
    public let frame: FeatureFrame
    public let featureMax: [Float]
    public let featureSum: [Float]
    public let featureCount: [Float]
    /// The encoder's raw residual, `[1, tokens, 384]` fp16 (CLS, 4 registers, patches).
    public let residual: MLMultiArray
    public let timings: StageTimings
    private let z: MLMultiArray

    init(frame: FeatureFrame, z: MLMultiArray, featureMax: [Float], featureSum: [Float], featureCount: [Float], residual: MLMultiArray, timings: StageTimings) {
        self.frame = frame
        self.z = z
        self.featureMax = featureMax
        self.featureSum = featureSum
        self.featureCount = featureCount
        self.residual = residual
        self.timings = timings
    }

    /// Exact activation of `feature` in every patch, a strided read of `z`.
    public func column(_ feature: Int) -> FeatureColumn {
        let features = frame.layout.featureCount
        let patchStride = z.strides[1].intValue
        precondition(z.strides[2].intValue == 1, "z feature axis must be contiguous")
        return z.buffer(of: Float16.self) {
            FeatureColumn(feature: feature, readingFrom: $0, patchCount: frame.patchCount, featureCount: features, patchStride: patchStride)
        }
    }

    /// The whole residual `[tokens * width]` in token order (CLS, registers, patches), for the causal edit.
    public func residualValues() -> (values: [Float], tokens: Int, width: Int) {
        let tokens = residual.shape[1].intValue, width = residual.shape[2].intValue
        return (residualRows(Array(0..<tokens)).flatMap { $0 }, tokens, width)
    }

    /// Residual rows for the given token indices, as Float.
    public func residualRows(_ tokens: [Int]) -> [[Float]] {
        let width = residual.shape[2].intValue
        let tokenStride = residual.strides[1].intValue, channelStride = residual.strides[2].intValue
        return residual.buffer(of: Float16.self) { pointer in
            tokens.map { token in (0..<width).map { Float(pointer[token * tokenStride + $0 * channelStride]) } }
        }
    }
}

/// Per-stage wall-clock times in milliseconds.
public struct StageTimings: Equatable, Sendable {
    public var preprocess: Double = 0
    public var encoder: Double = 0
    public var topk: Double = 0
    public var decode: Double = 0

    /// Encoder + top-k, the SC1 number.
    public var model: Double { encoder + topk }
}

/// Runs encoder then top-k on one preprocessed frame and decodes the result (05 section 3).
public struct FrameAnalyzer: Sendable {
    public let models: ModelSet

    public init(models: ModelSet) {
        self.models = models
    }

    /// - Parameter input: a `inputSize` x `inputSize` 32BGRA buffer from `Preprocessor`.
    /// - Throws: the Core ML error, or `FeatureFrame.DecodingError` if outputs do not match the layout.
    public func analyse(_ input: CVPixelBuffer, preprocessMilliseconds: Double = 0) async throws -> FrameAnalysis {
        var timings = StageTimings(preprocess: preprocessMilliseconds)
        let clock = ContinuousClock()

        var start = clock.now
        let encoded = try await models.encoder.prediction(from: try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: input)]))
        timings.encoder = start.duration(to: clock.now).milliseconds

        guard let z = encoded.featureValue(for: "z")?.multiArrayValue,
              let residual = encoded.featureValue(for: "residual")?.multiArrayValue,
              let featureMax = encoded.featureValue(for: "featureMax")?.multiArrayValue,
              let featureSum = encoded.featureValue(for: "featureSum")?.multiArrayValue,
              let featureCount = encoded.featureValue(for: "featureCount")?.multiArrayValue
        else { throw ContractError.interface(role: .encoder, detail: "did not return its contract outputs") }

        start = clock.now
        // The same MLMultiArray goes straight into the top-k model; Swift never copies z.
        let ranked = try await models.topk.prediction(from: try MLDictionaryFeatureProvider(dictionary: ["z": MLFeatureValue(multiArray: z)]))
        timings.topk = start.duration(to: clock.now).milliseconds

        start = clock.now
        let layout = models.contract.layout
        let groupIndices = try (0..<layout.groupCount).map { group in
            guard let array = ranked.featureValue(for: "indices_g\(group)")?.multiArrayValue else {
                throw ContractError.interface(role: .topk, detail: "did not return indices_g\(group)")
            }
            return array.denseRows(of: Int32.self)
        }
        guard let values = ranked.featureValue(for: "values")?.multiArrayValue else {
            throw ContractError.interface(role: .topk, detail: "did not return values")
        }
        let frame = try FeatureFrame(
            groupIndices: groupIndices, values: values.denseRows(of: Float16.self).map(Float.init),
            layout: layout, patchCount: models.contract.grid.patchCount)
        let maxima = featureMax.floatValues(), sums = featureSum.floatValues(), counts = featureCount.floatValues()
        timings.decode = start.duration(to: clock.now).milliseconds
        return FrameAnalysis(
            frame: frame, z: z, featureMax: maxima, featureSum: sums, featureCount: counts, residual: residual, timings: timings)
    }
}

public extension Duration {
    /// The duration in milliseconds, for stage timings and perf logs.
    var milliseconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) * 1000 + Double(attoseconds) / 1e15
    }
}
