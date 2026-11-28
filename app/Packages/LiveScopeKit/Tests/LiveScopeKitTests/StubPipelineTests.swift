import CoreVideo
import Foundation
import LiveScopeCore
import LiveScopeEngine
import Testing

/// Contract checks that need a prediction on the stub set: the `z` handoff, slot layout, columns and reductions.
@Suite(.enabled(if: TestArtifacts.isPresent && TestArtifacts.hasFixtureFrame, TestArtifacts.skipReason))
struct StubPipelineTests {
    struct FixtureInfo: Decodable {
        let inputSize: Int
        let patches: [Int]
        let tokenRows: [Int]
    }

    func analyseFixtureFrame() async throws -> (FrameAnalysis, ModelSet) {
        let models = try await TestArtifacts.modelSet()
        let frame = try PixelBuffers.load(TestArtifacts.root.appending(path: "fixtures/frame.jpg"))
        let input = try Preprocessor(outputSide: models.contract.grid.inputSize).process(frame)
        return (try await FrameAnalyzer(models: models).analyse(input), models)
    }

    @Test func `top-k slots decode with group offsets into their own groups`() async throws {
        let (analysis, models) = try await analyseFixtureFrame()
        let layout = models.contract.layout
        let frame = analysis.frame
        #expect(frame.patchCount == models.contract.grid.patchCount)
        var nonEmpty = 0
        for patch in 0..<frame.patchCount {
            for group in 0..<layout.groupCount {
                let range = layout.slotRange(ofGroup: group)
                let lower = layout.groupOffsets[group], upper = layout.groupSizes[group]
                var previous = Float.infinity
                for slot in range {
                    let value = frame.values[patch * layout.slotsPerPatch + slot]
                    #expect(value <= previous, "group \(group) slots must be sorted descending")
                    previous = value
                    guard value > 0 else { continue }
                    nonEmpty += 1
                    let id = Int(frame.indices[patch * layout.slotsPerPatch + slot])
                    #expect(id >= lower && id < upper, "slot \(slot) id \(id) outside group \(group)")
                }
            }
        }
        #expect(nonEmpty > 0)
    }

    @Test func `slot values equal the exact z column of their feature`() async throws {
        let (analysis, _) = try await analyseFixtureFrame()
        let frame = analysis.frame
        for patch in [0, 37, 128, frame.patchCount - 1] {
            for activation in frame.activations(atPatch: patch, level: .fine).prefix(6) {
                let column = analysis.column(activation.feature)
                #expect(column.values[patch] == activation.value, "patch \(patch) feature \(activation.feature)")
            }
        }
    }

    @Test func `featureMax, featureSum and featureCount agree with the columns`() async throws {
        let (analysis, _) = try await analyseFixtureFrame()
        let candidates = Set(analysis.frame.activations(atPatch: 100, level: .fine).map(\.feature)).prefix(8)
        #expect(!candidates.isEmpty)
        for feature in candidates {
            let column = analysis.column(feature)
            #expect(analysis.featureMax[feature] == column.maximum)
            #expect(analysis.featureCount[feature] == Float(column.values.count { $0 > 0 }))
            let sum = column.values.reduce(0, +)
            // featureSum is accumulated in fp16 inside the graph.
            #expect(abs(analysis.featureSum[feature] - sum) <= max(0.01 * abs(sum), 0.05), "feature \(feature): \(analysis.featureSum[feature]) vs \(sum)")
        }
    }

    @Test func `fixture frame residual matches PyTorch rows (channel order, crop, scale)`() async throws {
        let (analysis, models) = try await analyseFixtureFrame()
        let info = try JSONDecoder().decode(FixtureInfo.self, from: Data(contentsOf: TestArtifacts.root.appending(path: "fixtures/frame.json")))
        #expect(info.inputSize == models.contract.grid.inputSize)
        let expected = try NumpyArray(contentsOf: TestArtifacts.root.appending(path: "fixtures/frame-residual.npy"))
        #expect(expected.shape == [info.tokenRows.count, 384])
        let rows = analysis.residualRows(info.tokenRows)
        var cosines: [Double] = []
        for (row, values) in rows.enumerated() {
            cosines.append(cosine(values, Array(expected.values[(row * 384)..<((row + 1) * 384)])))
        }
        print("fixture residual cosines: \(cosines.map { String(format: "%.5f", $0) }.joined(separator: " "))")
        #expect(cosines.allSatisfy { $0 >= 0.99 }, "cosines \(cosines)")
    }

    @Test func `swapped channels fail the residual check`() async throws {
        let models = try await TestArtifacts.modelSet()
        let original = try PixelBuffers.load(TestArtifacts.root.appending(path: "fixtures/frame.jpg"))
        let swapped = PixelBuffers.make(width: 1280, height: 720) { x, y in
            let (b, g, r, _) = PixelBuffers.pixel(original, x: x, y: y)
            return (r, g, b)
        }
        let input = try Preprocessor(outputSide: models.contract.grid.inputSize).process(swapped)
        let analysis = try await FrameAnalyzer(models: models).analyse(input)
        let info = try JSONDecoder().decode(FixtureInfo.self, from: Data(contentsOf: TestArtifacts.root.appending(path: "fixtures/frame.json")))
        let expected = try NumpyArray(contentsOf: TestArtifacts.root.appending(path: "fixtures/frame-residual.npy"))
        let rows = analysis.residualRows(info.tokenRows)
        let worst = rows.enumerated().map { cosine($1, Array(expected.values[($0 * 384)..<(($0 + 1) * 384)])) }.min() ?? 1
        print("swapped-channel worst cosine: \(worst)")
        #expect(worst < 0.99)
    }
}
