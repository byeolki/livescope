import Foundation
import LiveScopeCore
import Testing

struct MapOverlayTests {
    @Test func `each patch takes the strongest rail feature by value over scale`() {
        let side = 2
        let first = FeatureColumn(feature: 10, values: [2, 0, 1, 0])
        let second = FeatureColumn(feature: 20, values: [1, 3, 0, 0])
        let overlay = MapOverlay(side: side, railColumns: [first, nil, second], scales: [4, nil, 2])
        // patch 0: 0.5 vs 0.5 -> first slot keeps it (ties go to the earlier slot); patch 1: second (1.5 -> 1).
        #expect(overlay.slots == [0, 2, 0, MapOverlay.noSlot])
        #expect(overlay.strengths == [0.5, 1, 0.25, 0])
    }

    @Test func `an empty rail leaves every patch clear`() {
        let overlay = MapOverlay(side: 3, railColumns: [nil, nil, nil, nil, nil], scales: [nil, nil, nil, nil, nil])
        #expect(overlay.slots.allSatisfy { $0 == MapOverlay.noSlot })
    }
}

struct PatchSmootherTests {
    @Test func `smoothing follows the patch time constant and starts at the first value`() {
        var smoother = PatchSmoother(tau: 0.1)
        let first = smoother.update([FeatureColumn(feature: 1, values: [0, 1])], at: 0)
        #expect(first[0].values == [0, 1])
        let second = smoother.update([FeatureColumn(feature: 1, values: [1, 1])], at: 0.1)
        let alpha = Float(1 - exp(-1.0))
        #expect(abs(second[0].values[0] - alpha) < 1e-6)
        #expect(second[0].values[1] == 1)
    }

    @Test func `features not passed in a frame are forgotten`() {
        var smoother = PatchSmoother(tau: 1)
        _ = smoother.update([FeatureColumn(feature: 1, values: [0])], at: 0)
        _ = smoother.update([FeatureColumn(feature: 2, values: [0])], at: 1)
        let back = smoother.update([FeatureColumn(feature: 1, values: [1])], at: 2)
        #expect(back[0].values == [1], "a returning feature restarts at its raw value")
    }
}

