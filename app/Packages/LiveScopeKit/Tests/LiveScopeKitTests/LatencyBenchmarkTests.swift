import CoreML
import Foundation
import LiveScopeCore
import LiveScopeEngine
import Testing

/// Mac proxy for SC1 and the `outputBackings` question (04 section 2.2). Opt-in: `LIVESCOPE_BENCH=1 swift test`.
@Suite(.enabled(if: TestArtifacts.isPresent && ProcessInfo.processInfo.environment["LIVESCOPE_BENCH"] == "1", "set LIVESCOPE_BENCH=1 to run"))
struct LatencyBenchmarkTests {
    static let iterations = 120

    func percentiles(_ samples: [Double]) -> String {
        var stats = LatencyStats(capacity: samples.count)
        samples.forEach { stats.record($0) }
        return String(format: "p50 %.2f ms, p95 %.2f ms", stats.p50 ?? 0, stats.p95 ?? 0)
    }

    @Test func `encoder plus top-k on contract compute units`() async throws {
        let models = try await TestArtifacts.modelSet()
        let frame = try PixelBuffers.load(TestArtifacts.root.appending(path: "fixtures/frame.jpg"))
        let analyser = try ModelFrameAnalyser(models: models)
        let captured = CapturedFrame(pixelBuffer: frame, timestamp: 0, isMirroredForDisplay: false)
        for _ in 0..<10 { _ = try await analyser.analyse(captured) }
        var model: [Double] = [], encoder: [Double] = [], topk: [Double] = [], preprocess: [Double] = [], decode: [Double] = []
        for _ in 0..<Self.iterations {
            let (analysis, milliseconds) = try await analyser.analyse(captured)
            model.append(milliseconds)
            encoder.append(analysis.timings.encoder)
            topk.append(analysis.timings.topk)
            preprocess.append(analysis.timings.preprocess)
            decode.append(analysis.timings.decode)
        }
        print("BENCH preprocess \(percentiles(preprocess))")
        print("BENCH encoder \(percentiles(encoder))")
        print("BENCH topk (z handoff + top-k) \(percentiles(topk))")
        print("BENCH decode \(percentiles(decode))")
        print("BENCH encoder+topk \(percentiles(model))")
    }

    @Test func `top-k with and without output backings`() async throws {
        let models = try await TestArtifacts.modelSet()
        let frame = try PixelBuffers.load(TestArtifacts.root.appending(path: "fixtures/frame.jpg"))
        let input = try Preprocessor(outputSide: models.contract.grid.inputSize).process(frame)
        let encoded = try await models.encoder.prediction(from: try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: input)]))
        let z = try #require(encoded.featureValue(for: "z")?.multiArrayValue)
        let patches = models.contract.grid.patchCount
        let layout = models.contract.layout

        func time(_ options: () throws -> MLPredictionOptions) async throws -> [Double] {
            var samples: [Double] = []
            for iteration in 0..<(Self.iterations + 10) {
                let opts = try options()
                let provider = try MLDictionaryFeatureProvider(dictionary: ["z": MLFeatureValue(multiArray: z)])
                let start = ContinuousClock.now
                _ = try await models.topk.prediction(from: provider, options: opts)
                let elapsed = ContinuousClock.now - start
                if iteration >= 10 { samples.append(Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000) }
            }
            return samples
        }

        let plain = try await time { MLPredictionOptions() }
        let backed = try await time {
            let options = MLPredictionOptions()
            var backings: [String: Any] = [:]
            for (group, slots) in layout.slotsPerGroup.enumerated() {
                backings["indices_g\(group)"] = try MLMultiArray(shape: [1, NSNumber(value: patches), NSNumber(value: slots)], dataType: .int32)
            }
            backings["values"] = try MLMultiArray(shape: [1, NSNumber(value: patches), NSNumber(value: layout.slotsPerPatch)], dataType: .float16)
            options.outputBackings = backings
            return options
        }
        print("BENCH topk plain \(percentiles(plain))")
        print("BENCH topk with outputBackings \(percentiles(backed))")
    }
}
