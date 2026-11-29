import CoreML
import Foundation
import LiveScopeCore

/// Runs the causal readout (05 section 8): three residuals (original, feature removed, control removed) through the
/// tail at batch 3, softmaxed. Frozen: called once per still. Live: `readoutIfIdle` skips a frame while busy.
public actor CausalEngine {
    /// CLS plus 4 registers precede the patch tokens (04 section 2.1).
    public static let patchTokenOffset = 5

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case noLogits
        case shape(String)

        public var description: String {
            switch self {
            case .noLogits: "the readout model returned no logits"
            case .shape(let detail): "the readout model input \(detail)"
            }
        }
    }

    private let tail: TailModel
    private let decoder: DecoderDirections
    public nonisolated let classes: [String]
    private var isBusy = false

    public init(tail: MLModel, decoder: DecoderDirections, classes: [String]) {
        self.tail = TailModel(model: tail)
        self.decoder = decoder
        self.classes = classes
    }

    /// The edit subjects for one readout.
    public struct Request: Sendable {
        public let residual: [Float]
        public let tokens: Int
        public let width: Int
        public let column: FeatureColumn
        public let control: ControlChoice
        /// The matched control's column; nil for the random-direction fallback.
        public let controlColumn: FeatureColumn?

        public init(residual: [Float], tokens: Int, width: Int, column: FeatureColumn, control: ControlChoice, controlColumn: FeatureColumn?) {
            self.residual = residual
            self.tokens = tokens
            self.width = width
            self.column = column
            self.control = control
            self.controlColumn = controlColumn
        }
    }

    /// Live mode: nil while a readout is already running, so the camera never queues readouts.
    public func readoutIfIdle(_ request: Request) async throws -> CausalReadout? {
        guard !isBusy else { return nil }
        return try await readout(request)
    }

    public func readout(_ request: Request) async throws -> CausalReadout {
        isBusy = true
        defer { isBusy = false }
        let rows = Self.residualRows(for: request, decoder: decoder)
        let input = try MLMultiArray(shape: [3, NSNumber(value: request.tokens), NSNumber(value: request.width)], dataType: .float16)
        guard input.count == rows.count else { throw Failure.shape("has \(input.count) values, expected \(rows.count)") }
        input.withUnsafeMutableBytes { raw, strides in
            let pointer = raw.bindMemory(to: Float16.self)
            let (batchStride, tokenStride, channelStride) = (strides[0], strides[1], strides[2])
            for batch in 0..<3 {
                for token in 0..<request.tokens {
                    for channel in 0..<request.width {
                        let source = (batch * request.tokens + token) * request.width + channel
                        pointer[batch * batchStride + token * tokenStride + channel * channelStride] = Float16(rows[source])
                    }
                }
            }
        }
        let provider = try MLDictionaryFeatureProvider(dictionary: ["residual": MLFeatureValue(multiArray: input)])
        let output = try await tail.predict(provider)
        guard let logits = output.featureValue(for: "logits")?.multiArrayValue else { throw Failure.noLogits }
        let classCount = logits.shape[1].intValue
        return CausalReadout(logits: logits.floatValues(), classCount: classCount, feature: request.column.feature, controlChoice: request.control)
    }

    /// Original, ablated and control residuals, concatenated (pure; tested without a model).
    public static func residualRows(for request: Request, decoder: DecoderDirections) -> [Float] {
        let ablated = Ablation.apply(
            residual: request.residual, width: request.width, patchTokenOffset: patchTokenOffset,
            column: request.column.values, direction: decoder.direction(request.column.feature))
        let control: [Float]
        switch request.control {
        case .matched(let feature):
            let column = request.controlColumn?.values ?? Array(repeating: 0, count: request.column.values.count)
            control = Ablation.apply(
                residual: request.residual, width: request.width, patchTokenOffset: patchTokenOffset,
                column: column, direction: decoder.direction(feature))
        case .randomDirection:
            let direction = RandomDirection.make(feature: request.column.feature, width: request.width, length: decoder.rowLength)
            control = Ablation.apply(
                residual: request.residual, width: request.width, patchTokenOffset: patchTokenOffset,
                column: request.column.values, direction: direction)
        }
        return request.residual + ablated + control
    }
}

/// The tail model as a value the actor can hand to Core ML's async prediction.
private struct TailModel: @unchecked Sendable {
    // MLModel is safe for concurrent predictions but not annotated Sendable; this wrapper is immutable.
    let model: MLModel

    func predict(_ provider: sending MLDictionaryFeatureProvider) async throws -> any MLFeatureProvider {
        try await model.prediction(from: provider)
    }
}
