import CoreML
import CoreVideo
import Foundation
import LiveScopeCore
import LiveScopeEngine
@testable import LiveScopeUI
import Testing

/// Headless Mac proxy for the iPhone pipeline (Neural Engine available, unlike the simulator): the app's own
/// preprocess -> encoder -> top-k -> decode -> column reads + stabiliser path on the real models, fed the sample
/// photos at 30 fps (`LIVESCOPE_BENCH_FPS`) for `LIVESCOPE_BENCH_SECONDS` (default 120), then the S5 tail at batch 3.
/// Opt-in: `LIVESCOPE_PIPELINE_BENCH=1 LIVESCOPE_BENCH_UNITS=contract|all swift test --filter PipelineBenchmarkTests`.
/// `contract` uses the app's units (ADR-019); `all` lets the encoder and tail use the GPU too (top-k stays CPU-only,
/// as ADR-019 forbids the GPU for it). Prints `PIPEBENCH` lines and writes JSON to `LIVESCOPE_BENCH_OUT` when set.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LIVESCOPE_PIPELINE_BENCH"] == "1", "set LIVESCOPE_PIPELINE_BENCH=1 to run"))
struct PipelineBenchmarkTests {
    nonisolated static let environment = ProcessInfo.processInfo.environment
    /// Source rate; `LIVESCOPE_BENCH_FPS` raises it to find the saturation throughput.
    static let framesPerSecond = Double(environment["LIVESCOPE_BENCH_FPS"] ?? "") ?? 30
    static let tailIterations = 100

    static var artifacts: URL { Snapshot.appDirectory.appending(path: "Artifacts") }

    static func milliseconds(since start: ContinuousClock.Instant) -> Double { start.duration(to: .now).milliseconds }

    static func percentiles(_ values: [Double]) -> [String: Double] {
        ["p50": PerfWindow.percentile(values, 50) ?? 0, "p95": PerfWindow.percentile(values, 95) ?? 0, "p99": PerfWindow.percentile(values, 99) ?? 0]
    }

    static func thermalName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    @Test func `the app pipeline at 30 fps on the Neural Engine`() async throws {
        let unitsName = Self.environment["LIVESCOPE_BENCH_UNITS"] ?? "contract"
        let units: [ModelRole: MLComputeUnits] = unitsName == "all" ? [.encoder: .all, .tail: .all] : [:]
        let seconds = Double(Self.environment["LIVESCOPE_BENCH_SECONDS"] ?? "") ?? 120
        var report: [String: Any] = ["units": unitsName, "seconds": seconds, "framesPerSecond": Self.framesPerSecond]

        // Compile once (what installing the app does), then the first load in this process (ANE compile when the
        // e5rt cache is empty) and a second load (warm).
        let directory = FileManager.default.temporaryDirectory.appending(path: "livescope-bench-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var compiled: [String: URL] = [:]
        var compileMilliseconds: [String: Double] = [:]
        for name in ["LiveScopeEncoder", "LiveScopeTopK", "LiveScopeTail"] {
            let start = ContinuousClock.now
            let temporary = try await MLModel.compileModel(at: Self.artifacts.appending(path: "\(name).mlpackage"))
            compileMilliseconds[name] = Self.milliseconds(since: start)
            let destination = directory.appending(path: "\(name).mlmodelc")
            try FileManager.default.moveItem(at: temporary, to: destination)
            compiled[name] = destination
        }
        let urls = ModelURLs(
            encoder: try #require(compiled["LiveScopeEncoder"]), topk: try #require(compiled["LiveScopeTopK"]),
            tail: try #require(compiled["LiveScopeTail"]), catalogDirectory: Self.artifacts.appending(path: "FeatureCatalog"))
        var start = ContinuousClock.now
        _ = try await ModelSet.load(from: urls, computeUnits: units)
        let firstLoad = Self.milliseconds(since: start)
        start = ContinuousClock.now
        let models = try await ModelSet.load(from: urls, computeUnits: units)
        let warmLoad = Self.milliseconds(since: start)
        report["compileMilliseconds"] = compileMilliseconds
        report["firstLoadMilliseconds"] = firstLoad
        report["warmLoadMilliseconds"] = warmLoad
        print(String(format: "PIPEBENCH load units=%@ first=%.0f ms warm=%.0f ms compile=%@", unitsName, firstLoad, warmLoad, compileMilliseconds.description))

        let photoURLs = try FileManager.default.contentsOfDirectory(at: Self.artifacts.appending(path: "SamplePhotos"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        try #require(!photoURLs.isEmpty, "run scripts/fetch-sample-photos.sh")

        // The app's loop: newest-only frames from a 30 fps source, one inference in flight.
        let engine = FeatureEngine(analyser: try ModelFrameAnalyser(models: models))
        var presenter = RailPresenter(bundle: models.catalogBundle, layout: models.contract.layout)
        let source = ReplaySource(photoURLs: photoURLs, framesPerSecond: Self.framesPerSecond)
        let frames = source.frames
        var window = PerfWindow(start: ProcessInfo.processInfo.systemUptime)
        var thermal: [String: Int] = [:]
        var lastThermalSample = 0.0
        var latest: FrameAnalysis?
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        await source.start()
        for await frame in frames {
            let now = ProcessInfo.processInfo.systemUptime
            if now >= deadline { break }
            if now - lastThermalSample >= 1 {
                thermal[Self.thermalName(ProcessInfo.processInfo.thermalState), default: 0] += 1
                lastThermalSample = now
            }
            let frameStart = ContinuousClock.now
            guard let output = await engine.process(frame) else { continue }
            let analysis = output.analysis
            let railStart = ContinuousClock.now
            _ = presenter.update(
                frame: analysis.frame, side: models.contract.grid.side, at: frame.timestamp, spotlightFeature: nil,
                column: { analysis.column($0) })
            _ = presenter.railItems()
            let rail = Self.milliseconds(since: railStart)
            for (stage, value) in [("preprocess", analysis.timings.preprocess), ("encoder", analysis.timings.encoder),
                                   ("topk", analysis.timings.topk), ("decode", analysis.timings.decode), ("rail", rail)] {
                window.record(stage, milliseconds: value)
            }
            window.record("frame", milliseconds: Self.milliseconds(since: frameStart))
            window.frameAnalysed()
            latest = analysis
        }
        await source.stop()
        let end = ProcessInfo.processInfo.systemUptime
        let delivered = source.deliveredCount
        print("PIPEBENCH loop units=\(unitsName) \(window.summary(at: end, delivered: delivered))")
        print("PIPEBENCH thermal \(thermal)")
        report["fps"] = window.framesPerSecond(at: end)
        report["delivered"] = delivered
        report["analysed"] = window.analysed
        report["dropped"] = max(delivered - window.analysed, 0)
        report["stages"] = Dictionary(uniqueKeysWithValues: window.samples.map { ($0.key, Self.percentiles($0.value)) })
        report["thermalSeconds"] = thermal

        // S5: the tail at batch 3 (original, without the strongest rail feature, without its control).
        let analysis = try #require(latest)
        let feature = try #require(presenter.railItems().compactMap { $0 }.max { $0.strength < $1.strength }?.feature)
        let decoder = try CatalogBundle.loadDecoder(
            from: urls.catalogDirectory, featureCount: models.contract.layout.featureCount, width: models.residualWidth)
        let causal = CausalEngine(tail: models.tail, decoder: decoder, classes: models.catalogBundle.classes)
        let control = ControlPicker.pick(
            for: feature, featureSum: analysis.featureSum, featureCount: analysis.featureCount,
            isDense: { models.catalog.features[$0].dense })
        let (residual, tokens, width) = analysis.residualValues()
        let controlColumn: FeatureColumn? = if case .matched(let g) = control { analysis.column(g) } else { nil }
        let request = CausalEngine.Request(
            residual: residual, tokens: tokens, width: width, column: analysis.column(feature), control: control, controlColumn: controlColumn)
        var tail: [Double] = []
        for iteration in 0..<(Self.tailIterations + 5) {
            let tailStart = ContinuousClock.now
            _ = try await causal.readout(request)
            if iteration >= 5 { tail.append(Self.milliseconds(since: tailStart)) }
        }
        let tailStats = Self.percentiles(tail)
        report["tailBatch3"] = tailStats
        print(String(format: "PIPEBENCH tail batch3 p50=%.1f p95=%.1f p99=%.1f ms", tailStats["p50"] ?? 0, tailStats["p95"] ?? 0, tailStats["p99"] ?? 0))

        if let out = Self.environment["LIVESCOPE_BENCH_OUT"] {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(filePath: out))
        }
        #expect(window.analysed > 0)
    }
}
