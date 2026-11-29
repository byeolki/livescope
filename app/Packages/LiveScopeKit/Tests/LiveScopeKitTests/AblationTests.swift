import Foundation
import LiveScopeCore
import LiveScopeEngine
import Testing

/// 07 section 3 `AblationTests`.
struct AblationTests {
    static let width = 4

    /// 5 non-patch tokens then 3 patches; every value distinct.
    static let residual: [Float] = (0..<(8 * width)).map { Float($0) }

    func decoder(rows: [[Float]]) throws -> DecoderDirections {
        let bits = rows.flatMap { $0 }.map { Float16($0).bitPattern.littleEndian }
        let data = bits.withUnsafeBufferPointer { Data(buffer: $0) }
        return try DecoderDirections(data: data, featureCount: rows.count, width: Self.width)
    }

    @Test func `the edit subtracts z times d over the full column, patches only`() {
        let column: [Float] = [2, 0, 0.5]
        let direction: [Float] = [1, -1, 0.5, 0]
        let edited = Ablation.apply(residual: Self.residual, width: Self.width, patchTokenOffset: 5, column: column, direction: direction)
        #expect(Array(edited.prefix(5 * Self.width)) == Array(Self.residual.prefix(5 * Self.width)), "CLS and registers untouched")
        for (patch, z) in column.enumerated() {
            for channel in 0..<Self.width {
                let index = (5 + patch) * Self.width + channel
                #expect(edited[index] == Self.residual[index] - z * direction[channel])
            }
        }
    }

    @Test func `a patch outside the top-k slots is still edited, because the edit reads the column`() {
        // Patch 1 has a small activation that a crowded slot range would drop; the column still carries it.
        let column: [Float] = [0, 0.01, 0]
        let edited = Ablation.apply(residual: Self.residual, width: Self.width, patchTokenOffset: 5, column: column, direction: [1, 1, 1, 1])
        #expect(edited[6 * Self.width] == Self.residual[6 * Self.width] - 0.01)
    }

    @Test func `a zero column leaves the residual unchanged`() {
        let edited = Ablation.apply(residual: Self.residual, width: Self.width, patchTokenOffset: 5, column: [0, 0, 0], direction: [9, 9, 9, 9])
        #expect(edited == Self.residual)
    }

    @Test func `the control is active, not dense, not f, within 0.5x-2x on mass and patches, nearest on mass`() {
        // feature:          0     1      2      3     4     5
        let sums: [Float] = [10,   4.9,   12,    9,    30,   11]
        let counts: [Float] = [20, 20,    20,    9.9,  20,   20]
        let dense: Set<Int> = [5]
        // 1: mass 0.49x (out); 3: patches 0.495x (out); 4: mass 3x (out); 5: dense; 2 qualifies.
        #expect(ControlPicker.pick(for: 0, featureSum: sums, featureCount: counts, isDense: { dense.contains($0) }) == .matched(2))
        #expect(ControlPicker.pick(for: 4, featureSum: sums, featureCount: counts, isDense: { _ in false }) == .randomDirection)
    }

    @Test func `with no comparable feature the control falls back to a random direction, never empty`() {
        let choice = ControlPicker.pick(for: 0, featureSum: [5, 0, 0], featureCount: [3, 0, 0], isDense: { _ in false })
        #expect(choice == .randomDirection)
    }

    @Test func `the random direction is deterministic per feature and has the decoder row length`() throws {
        let decoder = try decoder(rows: [[0.6, 0.8, 0, 0], [0, 0, 0.8, 0.6]])
        #expect(abs(decoder.rowLength - 1) < 1e-3)
        let a = RandomDirection.make(feature: 7, width: 384, length: 0.25)
        #expect(a == RandomDirection.make(feature: 7, width: 384, length: 0.25))
        #expect(a != RandomDirection.make(feature: 8, width: 384, length: 0.25))
        #expect(abs(a.reduce(0) { $0 + $1 * $1 }.squareRoot() - 0.25) < 1e-5)
    }

    @Test func `the fallback control uses f's own coefficients with the random direction`() throws {
        let decoder = try decoder(rows: [[1, 0, 0, 0], [0, 1, 0, 0]])
        let column = FeatureColumn(feature: 0, values: [1, 0, 2])
        let request = CausalEngine.Request(
            residual: Self.residual, tokens: 8, width: Self.width, column: column, control: .randomDirection, controlColumn: nil)
        let rows = CausalEngine.residualRows(for: request, decoder: decoder)
        let control = Array(rows[(16 * Self.width)...])
        let random = RandomDirection.make(feature: 0, width: Self.width, length: decoder.rowLength)
        #expect(control == Ablation.apply(residual: Self.residual, width: Self.width, patchTokenOffset: 5, column: column.values, direction: random))
        #expect(Array(rows.prefix(8 * Self.width)) == Self.residual, "row 0 is the unedited original")
    }

    @Test func `the matched control is edited with its own column and direction`() throws {
        let decoder = try decoder(rows: [[1, 0, 0, 0], [0, 1, 0, 0]])
        let request = CausalEngine.Request(
            residual: Self.residual, tokens: 8, width: Self.width, column: FeatureColumn(feature: 0, values: [1, 0, 0]),
            control: .matched(1), controlColumn: FeatureColumn(feature: 1, values: [0, 3, 0]))
        let control = Array(CausalEngine.residualRows(for: request, decoder: decoder)[(16 * Self.width)...])
        #expect(control[6 * Self.width + 1] == Self.residual[6 * Self.width + 1] - 3)
        #expect(control[5 * Self.width] == Self.residual[5 * Self.width])
    }

    @Test func `the control is re-picked at most every 2 s, and at once for a new feature`() {
        var hold = ControlHold()
        var picks = 0
        let pick = { () -> ControlChoice in picks += 1; return .matched(picks) }
        #expect(hold.choice(for: 1, at: 0, pick: pick) == .matched(1))
        #expect(hold.choice(for: 1, at: 1.9, pick: pick) == .matched(1))
        #expect(hold.choice(for: 1, at: 2.0, pick: pick) == .matched(2))
        #expect(hold.choice(for: 9, at: 2.1, pick: pick) == .matched(3))
    }
}

/// 07 section 3 `CausalReadoutTests`.
struct CausalReadoutTests {
    func readout(_ original: [Float], _ ablated: [Float], _ control: [Float]) -> CausalReadout {
        CausalReadout(original: original, ablated: ablated, control: control, feature: 0, controlChoice: .randomDirection)
    }

    @Test func `logits become per-row probabilities`() {
        let readout = CausalReadout(logits: [0, 0, 1, 0, 2, 0], classCount: 2, feature: 3, controlChoice: .matched(4))
        #expect(abs(readout.original[0] - 0.5) < 1e-6)
        #expect(abs(readout.ablated.reduce(0, +) - 1) < 1e-6)
        #expect(readout.control[0] > 0.88)
    }

    @Test func `frozen readouts are exact and computed once`() {
        let display = ReadoutDisplay.frozen(readout([0.6, 0.3, 0.1], [0.2, 0.5, 0.3], [0.55, 0.35, 0.1]))
        #expect(display.classes == [0, 1, 2])
        #expect(display.rows == [[0.6, 0.3, 0.1], [0.2, 0.5, 0.3], [0.55, 0.35, 0.1]])
    }

    @Test func `live rows stay pinned to the original top 3 for at least 1 s`() {
        var display = ReadoutDisplay()
        display.update(readout([0.5, 0.3, 0.15, 0.05], [0.5, 0.3, 0.15, 0.05], [0.5, 0.3, 0.15, 0.05]), at: 0)
        #expect(display.classes == [0, 1, 2])
        let reordered = readout([0.1, 0.2, 0.3, 0.4], [0.1, 0.2, 0.3, 0.4], [0.1, 0.2, 0.3, 0.4])
        display.update(reordered, at: 0.5)
        #expect(display.classes == [0, 1, 2], "pinned before 1 s")
        display.update(reordered, at: 1.0)
        #expect(display.classes == [3, 2, 1])
    }

    @Test func `live probabilities are smoothed with a 250 ms time constant`() {
        var display = ReadoutDisplay()
        let low = readout([0.6, 0.3, 0.1], [0.2, 0.5, 0.3], [0.6, 0.3, 0.1])
        let high = readout([0.6, 0.3, 0.1], [0.6, 0.3, 0.1], [0.6, 0.3, 0.1])
        display.update(low, at: 0)
        display.update(high, at: 0.25)
        let alpha = Float(1 - exp(-1.0))
        #expect(abs(display.rows[1][0] - (0.2 + alpha * 0.4)) < 1e-5)
        #expect(display.rows[0] == [0.6, 0.3, 0.1])
    }
}

/// T1 acceptance on the confirmed layer-11 set: the stub fixture frame against livescope-ml's Core ML fp16 readout of
/// the same file (`artifacts/4addb00fe6ff/readout-coreml.json`, entry `stub-fixture-frame.jpg`, sha256 43a4d9f8…,
/// level fine: feature #6368, control #1648; values on the original's top 3 classes).
@Suite(.enabled(if: CausalArtifacts.isLayer11SetInstalled, "install the layer-11 set: scripts/fetch-artifacts.sh …/artifacts/4addb00fe6ff"))
struct CausalAcceptanceTests {
    static let tolerance: Float = 0.02
    static let feature = 6368
    /// The control livescope-ml used; the app's own picker may choose #250 instead (a near-tie on mass, see below).
    static let mlControl = 1648
    static let expectedClasses = ["digital clock", "envelope", "cash machine"]
    static let mlOriginal: [Float] = [0.27655, 0.1369, 0.0683]
    static let mlAblated: [Float] = [0.28536, 0.1296, 0.0756]
    static let mlControlRow: [Float] = [0.25454, 0.1593, 0.0669]

    func readout(control: ControlChoice) async throws -> (CausalReadout, FrameAnalysis, ModelSet) {
        let models = try await TestArtifacts.modelSet()
        let frame = try PixelBuffers.load(TestArtifacts.fixturesDirectory.appending(path: "frame.jpg"))
        let input = try Preprocessor(outputSide: models.contract.grid.inputSize).process(frame)
        let analysis = try await FrameAnalyzer(models: models).analyse(input)
        let decoder = try CatalogBundle.loadDecoder(
            from: TestArtifacts.root.appending(path: "FeatureCatalog"), featureCount: models.contract.layout.featureCount, width: 384)
        let engine = CausalEngine(tail: models.tail, decoder: decoder, classes: models.catalogBundle.classes)
        let (residual, tokens, width) = analysis.residualValues()
        let controlColumn: FeatureColumn? = if case .matched(let g) = control { analysis.column(g) } else { nil }
        let readout = try await engine.readout(.init(
            residual: residual, tokens: tokens, width: width, column: analysis.column(Self.feature), control: control,
            controlColumn: controlColumn))
        return (readout, analysis, models)
    }

    /// The change each edit causes matches livescope-ml's within 0.02.
    @Test func `the ablation and control edits move the readout like livescope-ml's`() async throws {
        let (readout, _, models) = try await readout(control: .matched(Self.mlControl))
        let top = readout.topClasses()
        #expect(top.map { models.catalogBundle.classes[$0] } == Self.expectedClasses)
        let ablationDelta = top.map { readout.ablated[$0] - readout.original[$0] }
        let controlDelta = top.map { readout.control[$0] - readout.original[$0] }
        let mlAblationDelta = zip(Self.mlAblated, Self.mlOriginal).map { $0 - $1 }
        let mlControlDelta = zip(Self.mlControlRow, Self.mlOriginal).map { $0 - $1 }
        print("ablation delta \(ablationDelta), livescope-ml \(mlAblationDelta); control delta \(controlDelta), livescope-ml \(mlControlDelta)")
        #expect(zip(ablationDelta, mlAblationDelta).allSatisfy { abs($0 - $1) <= Self.tolerance })
        #expect(zip(controlDelta, mlControlDelta).allSatisfy { abs($0 - $1) <= Self.tolerance })
    }

    /// Both #250 and #1648 satisfy the control windows; "nearest on mass" picks between them on differences of a few
    /// units of mass, so the app (fp16 Core ML) and livescope-ml can legitimately differ here.
    @Test func `the control picker follows the rule, and livescope-ml's choice also qualifies`() async throws {
        let (_, analysis, models) = try await readout(control: .randomDirection)
        let choice = ControlPicker.pick(
            for: Self.feature, featureSum: analysis.featureSum, featureCount: analysis.featureCount,
            isDense: { models.catalog.features[$0].dense })
        guard case .matched(let picked) = choice else {
            Issue.record("expected a matched control, got the random-direction fallback")
            return
        }
        for candidate in [picked, Self.mlControl] {
            #expect(ControlPicker.window.contains(analysis.featureSum[candidate] / analysis.featureSum[Self.feature]))
            #expect(ControlPicker.window.contains(analysis.featureCount[candidate] / analysis.featureCount[Self.feature]))
        }
        let pickedDistance = abs(analysis.featureSum[picked] - analysis.featureSum[Self.feature])
        let mlDistance = abs(analysis.featureSum[Self.mlControl] - analysis.featureSum[Self.feature])
        #expect(pickedDistance <= mlDistance)
    }

    /// Original, ablated and control rows match livescope-ml's Core ML readout of the same file within 0.02.
    @Test func `the readout rows match the Core ML reference within 0.02`() async throws {
        let (readout, _, _) = try await readout(control: .matched(Self.mlControl))
        let top = readout.topClasses()
        for (row, reference, name) in [
            (readout.original, Self.mlOriginal, "original"), (readout.ablated, Self.mlAblated, "without #6368"),
            (readout.control, Self.mlControlRow, "without #1648"),
        ] {
            let actual = top.map { row[$0] }
            print("\(name) \(actual), Core ML reference \(reference)")
            #expect(zip(actual, reference).allSatisfy { abs($0 - $1) <= Self.tolerance }, "\(name): \(actual) vs \(reference)")
        }
    }
}

enum CausalArtifacts {
    static var isLayer11SetInstalled: Bool {
        guard TestArtifacts.isPresent,
              let source = try? String(contentsOf: TestArtifacts.root.appending(path: "SOURCE"), encoding: .utf8) else { return false }
        return source.contains("4addb00fe6ff") && source.contains("(FeatureCatalog)")
    }
}
