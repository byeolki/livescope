import CoreVideo
import Foundation
import LiveScopeCore

/// Turns one captured frame into an analysis; the real one runs the preprocessor and the two models.
public protocol FrameAnalysing: Sendable {
    associatedtype Analysis: Sendable
    func analyse(_ frame: CapturedFrame) async throws -> (analysis: Analysis, modelMilliseconds: Double)
}

/// What the engine publishes per analysed frame: the camera buffer that was analysed (for display) and its result.
public struct EngineOutput<Analysis: Sendable>: Sendable {
    public let frame: CapturedFrame
    public let analysis: Analysis
    public let statistics: EngineStatistics
}

/// HUD numbers (05 section 9).
public struct EngineStatistics: Equatable, Sendable {
    public var framesPerSecond: Double
    public var modelP50: Double?
    public var modelP95: Double?
    public var thermal: ThermalLevel

    public init(framesPerSecond: Double = 0, modelP50: Double? = nil, modelP95: Double? = nil, thermal: ThermalLevel = .nominal) {
        self.framesPerSecond = framesPerSecond
        self.modelP50 = modelP50
        self.modelP95 = modelP95
        self.thermal = thermal
    }
}

/// Owns the analysis loop (05 section 3): one inference in flight, newest frame wins, outputs buffered newest-only.
public actor FeatureEngine<Analyser: FrameAnalysing> {
    public typealias Output = EngineOutput<Analyser.Analysis>

    private let analyser: Analyser
    private var latency = LatencyStats()
    private var frameRate = FrameRateCounter()
    private var gate = FrameGate()
    private var thermal = ThermalLevel.nominal
    private var isFrozen = false
    private let outputContinuation: AsyncStream<Output>.Continuation
    private let errorContinuation: AsyncStream<any Error>.Continuation

    public nonisolated let outputs: AsyncStream<Output>
    /// Analysis failures, for S1 `modelError`; the loop keeps running.
    public nonisolated let errors: AsyncStream<any Error>

    public init(analyser: Analyser) {
        self.analyser = analyser
        (outputs, outputContinuation) = AsyncStream.makeStream(of: Output.self, bufferingPolicy: .bufferingNewest(1))
        (errors, errorContinuation) = AsyncStream.makeStream(of: (any Error).self, bufferingPolicy: .bufferingNewest(4))
    }

    /// Consumes `frames` until the stream ends or the task is cancelled, publishing on `outputs`. Frames arriving
    /// while an analysis runs are dropped by the stream's newest-only buffer, so at most one frame waits.
    public func run(frames: AsyncStream<CapturedFrame>) async {
        for await frame in frames {
            if Task.isCancelled { break }
            if let output = await process(frame) { outputContinuation.yield(output) }
        }
    }

    /// Analyses `frame` unless the engine is frozen or the thermal gate skips it; errors go to `errors`.
    /// Callers that drive their own frame loop await this, which keeps one inference in flight.
    public func process(_ frame: CapturedFrame) async -> Output? {
        guard !isFrozen, gate.admit() else { return nil }
        do {
            let (analysis, modelMilliseconds) = try await analyser.analyse(frame)
            record(modelMilliseconds: modelMilliseconds)
            return Output(frame: frame, analysis: analysis, statistics: statistics)
        } catch {
            errorContinuation.yield(error)
            return nil
        }
    }

    /// Analyses a single frame outside the loop (sample photos, the frozen frame) and returns the output.
    public func analyseOnce(_ frame: CapturedFrame) async throws -> Output {
        let (analysis, modelMilliseconds) = try await analyser.analyse(frame)
        record(modelMilliseconds: modelMilliseconds)
        return Output(frame: frame, analysis: analysis, statistics: statistics)
    }

    /// Freeze (S2): the camera keeps running, the engine stops consuming frames so resume is instant.
    public func setFrozen(_ frozen: Bool) {
        isFrozen = frozen
    }

    public func setThermal(_ level: ThermalLevel) {
        thermal = level
        gate.rate = ThermalPolicy.rate(for: level)
    }

    public var statistics: EngineStatistics {
        EngineStatistics(framesPerSecond: frameRate.framesPerSecond, modelP50: latency.p50, modelP95: latency.p95, thermal: thermal)
    }

    private func record(modelMilliseconds: Double) {
        latency.record(modelMilliseconds)
        frameRate.record(at: ProcessInfo.processInfo.systemUptime)
    }
}

/// The production analyser: crop and scale, then encoder and top-k.
public struct ModelFrameAnalyser: FrameAnalysing {
    private let analyzer: FrameAnalyzer
    private let preprocessor: SendablePreprocessor

    public init(models: ModelSet) throws {
        analyzer = FrameAnalyzer(models: models)
        preprocessor = SendablePreprocessor(try Preprocessor(outputSide: models.contract.grid.inputSize))
    }

    public func analyse(_ frame: CapturedFrame) async throws -> (analysis: FrameAnalysis, modelMilliseconds: Double) {
        let clock = ContinuousClock()
        let start = clock.now
        let input = try preprocessor.process(frame.pixelBuffer)
        let analysis = try await analyzer.analyse(input, preprocessMilliseconds: start.duration(to: clock.now).milliseconds)
        return (analysis, analysis.timings.model)
    }
}

/// The preprocessor is used only from the engine actor's serial loop, never concurrently.
private final class SendablePreprocessor: @unchecked Sendable {
    private let preprocessor: Preprocessor
    init(_ preprocessor: Preprocessor) { self.preprocessor = preprocessor }
    func process(_ buffer: CVPixelBuffer) throws -> CVPixelBuffer { try preprocessor.process(buffer) }
}
