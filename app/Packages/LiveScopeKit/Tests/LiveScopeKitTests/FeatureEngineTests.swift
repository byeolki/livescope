import CoreVideo
import Foundation
import LiveScopeCore
import LiveScopeEngine
import Testing

/// A slow fake model: each analysis waits until the test releases it, and in-flight work is counted.
final class GatedAnalyser: FrameAnalysing, @unchecked Sendable {
    // Mutated only through `lock`.
    private let lock = NSLock()
    private var inFlight = 0
    private(set) var maxInFlight = 0
    private(set) var analysed: [Double] = []
    private var releases: [CheckedContinuation<Void, Never>] = []
    let started: AsyncStream<Double>
    private let startedContinuation: AsyncStream<Double>.Continuation

    init() {
        (started, startedContinuation) = AsyncStream.makeStream(of: Double.self)
    }

    func analyse(_ frame: CapturedFrame) async throws -> (analysis: Double, modelMilliseconds: Double) {
        lock.withLock {
            inFlight += 1
            maxInFlight = max(maxInFlight, inFlight)
            analysed.append(frame.timestamp)
        }
        startedContinuation.yield(frame.timestamp)
        await withCheckedContinuation { continuation in lock.withLock { releases.append(continuation) } }
        lock.withLock { inFlight -= 1 }
        return (frame.timestamp, 10)
    }

    func releaseOne() {
        let next = lock.withLock { releases.isEmpty ? nil : releases.removeFirst() }
        next?.resume()
    }

    var snapshot: (maxInFlight: Int, analysed: [Double]) { lock.withLock { (maxInFlight, analysed) } }
}

func makeFrame(_ id: Double) -> CapturedFrame {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, 4, 4, kCVPixelFormatType_32BGRA, nil, &buffer)
    return CapturedFrame(pixelBuffer: buffer!, timestamp: id, isMirroredForDisplay: false)
}

struct FeatureEngineTests {
    @Test func `a slow model never queues more than one frame and the newest wins`() async throws {
        let analyser = GatedAnalyser()
        let engine = FeatureEngine(analyser: analyser)
        let streams = CaptureStreams()
        let loop = Task { await engine.run(frames: streams.frames) }
        var started = analyser.started.makeAsyncIterator()

        streams.frameContinuation.yield(makeFrame(1))
        #expect(await started.next() == 1)
        for id in 2...10 { streams.frameContinuation.yield(makeFrame(Double(id))) }
        analyser.releaseOne()

        #expect(await started.next() == 10)
        analyser.releaseOne()
        streams.frameContinuation.finish()
        await loop.value

        let snapshot = analyser.snapshot
        #expect(snapshot.analysed == [1, 10])
        #expect(snapshot.maxInFlight == 1)
    }

    @Test func `outputs carry the analysed frame and latency statistics`() async throws {
        let analyser = GatedAnalyser()
        let engine = FeatureEngine(analyser: analyser)
        let task = Task { try await engine.analyseOnce(makeFrame(7)) }
        var started = analyser.started.makeAsyncIterator()
        _ = await started.next()
        analyser.releaseOne()
        let output = try await task.value
        #expect(output.analysis == 7 && output.frame.timestamp == 7)
        #expect(output.statistics.modelP50 == 10)
    }

    @Test func `a frozen engine consumes no frames`() async throws {
        let analyser = GatedAnalyser()
        let engine = FeatureEngine(analyser: analyser)
        await engine.setFrozen(true)
        let streams = CaptureStreams()
        let loop = Task { await engine.run(frames: streams.frames) }
        streams.frameContinuation.yield(makeFrame(1))
        streams.frameContinuation.finish()
        await loop.value
        #expect(analyser.snapshot.analysed.isEmpty)
    }
}

struct ThermalPolicyTests {
    @Test(arguments: [
        (ThermalLevel.nominal, InferenceRate.everyFrame), (.fair, .everyFrame), (.serious, .everySecondFrame), (.critical, .paused),
    ])
    func `thermal levels map to inference rates`(level: ThermalLevel, rate: InferenceRate) {
        #expect(ThermalPolicy.rate(for: level) == rate)
    }

    @Test(arguments: [
        (InferenceRate.everyFrame, [true, true, true, true]),
        (.everySecondFrame, [true, false, true, false]),
        (.paused, [false, false, false, false]),
    ])
    func `frame gate admits frames at the rate`(rate: InferenceRate, admitted: [Bool]) {
        var gate = FrameGate(rate: rate)
        #expect((0..<4).map { _ in gate.admit() } == admitted)
    }

    @Test func `recovering from critical returns to full rate`() async throws {
        let analyser = GatedAnalyser()
        let engine = FeatureEngine(analyser: analyser)
        await engine.setThermal(.critical)
        #expect(await engine.statistics.thermal == .critical)
        await engine.setThermal(.fair)
        let streams = CaptureStreams()
        let loop = Task { await engine.run(frames: streams.frames) }
        var started = analyser.started.makeAsyncIterator()
        streams.frameContinuation.yield(makeFrame(3))
        #expect(await started.next() == 3)
        analyser.releaseOne()
        streams.frameContinuation.finish()
        await loop.value
    }
}
