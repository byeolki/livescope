import Foundation
import LiveScopeCore
import Testing

/// 07 section 3 `FeatureStabilizerTests`, on a small non-contract layout so nothing depends on 8/8/16.
struct FeatureStabilizerTests {
    /// G0 = 0..<4, G1 = 4..<8, G2 = 8..<16; 4 / 4 / 4 slots per patch.
    static let layout = SlotLayout(groupSizes: [4, 8, 16], slotsPerGroup: [4, 4, 4])!
    static let patchCount = 4
    static let frameInterval = 1.0 / 30

    /// A frame where each listed feature has `value` in every patch (scale 1, so its score is `min(value, 1.5)`);
    /// like the real top-k, a group keeps only its strongest `slotsPerGroup` features.
    static func frame(_ values: [Int: Float]) -> FeatureFrame {
        let layout = Self.layout
        var groupIndices = [[Int32]](repeating: [], count: layout.groupCount)
        var slotValues = [Float](repeating: 0, count: patchCount * layout.slotsPerPatch)
        for patch in 0..<patchCount {
            for group in 0..<layout.groupCount {
                let width = layout.slotsPerGroup[group]
                let ranked = values.filter { layout.group(ofFeature: $0.key) == group }
                    .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
                    .prefix(width)
                let start = layout.slotRange(ofGroup: group).lowerBound
                for slot in 0..<width {
                    let entry = slot < ranked.count ? Array(ranked)[slot] : nil
                    groupIndices[group].append(Int32((entry?.key ?? layout.groupOffsets[group]) - layout.groupOffsets[group]))
                    slotValues[patch * layout.slotsPerPatch + start + slot] = entry?.value ?? 0
                }
            }
        }
        return try! FeatureFrame(groupIndices: groupIndices, values: slotValues, layout: layout, patchCount: patchCount)
    }

    static func stabilizer(_ parameters: StabilizerParameters = .tuned, level: MatryoshkaLevel = .coarse, catalog: FeatureCatalog? = nil) -> FeatureStabilizer {
        let catalog = catalog ?? TestCatalog.make(layout: layout, interim: true)
        return FeatureStabilizer(catalog: catalog, layout: layout, showUnlabelled: false, parameters: parameters, level: level)
    }

    /// Feeds the same frame for `seconds` at `fps`, starting at `start`; returns the end time.
    @discardableResult
    static func run(_ stabilizer: inout FeatureStabilizer, _ values: [Int: Float], from start: Double, seconds: Double, fps: Double = 30) -> Double {
        let frame = frame(values)
        var time = start
        let steps = Int((seconds * fps).rounded())
        for _ in 0..<steps {
            time += 1 / fps
            stabilizer.update(frame, at: time)
        }
        return time
    }

    // MARK: Scores and EMA

    @Test func `score is the patch mean of value over scale, capped at 1.5`() {
        let catalog = TestCatalog.make(layout: Self.layout, interim: true, overrides: [1: .init(scale: 2)])
        let stabilizer = Self.stabilizer(catalog: catalog)
        let scores = stabilizer.rawScores(Self.frame([0: 0.5, 1: 1.0, 2: 9]))
        #expect(scores[0] == 0.5)
        #expect(scores[1] == 0.5)
        #expect(scores[2] == 1.5)
    }

    @Test func `time-based alpha gives the same score after 1 s at 30 and 15 fps`() {
        var at30 = Self.stabilizer(level: .coarse)
        var at15 = Self.stabilizer(level: .coarse)
        at30.update(Self.frame([0: 0.01]), at: 0)
        at15.update(Self.frame([0: 0.01]), at: 0)
        Self.run(&at30, [0: 1], from: 0, seconds: 1, fps: 30)
        Self.run(&at15, [0: 1], from: 0, seconds: 1, fps: 15)
        let expected = 1 - 0.99 * exp(-1 / StabilizerParameters.tuned.tauRail)
        #expect(abs((at30.scores[0] ?? 0) - expected) < 1e-9)
        #expect(abs((at15.scores[0] ?? 0) - expected) < 1e-9)
    }

    // MARK: Eligibility

    @Test func `interim catalog lets every live, non-dense feature into the rail as Feature #id`() {
        let catalog = TestCatalog.make(layout: Self.layout, interim: true)
        var stabilizer = Self.stabilizer(.off, level: .coarse, catalog: catalog)
        stabilizer.update(Self.frame([0: 0.4, 1: 0.3, 2: 0.2, 3: 0.1]), at: 0)
        #expect(Set(stabilizer.railFeatures.compactMap { $0 }) == [0, 1, 2, 3])
        #expect(stabilizer.railFeatures.compactMap { $0 }.allSatisfy { catalog.features[$0].displayName(isInterim: true) == "Feature #\($0)" })
    }

    @Test func `dense, dead and hidden-label features never enter the rail`() {
        let catalog = TestCatalog.make(layout: Self.layout, interim: false, overrides: [
            0: .init(labelShown: true, dense: true), 1: .init(labelShown: true, frequency: 0), 2: .init(labelShown: true),
        ])
        var stabilizer = Self.stabilizer(.off, level: .coarse, catalog: catalog)
        stabilizer.update(Self.frame([0: 1, 1: 1, 2: 0.2, 3: 0.9]), at: 0)
        #expect(stabilizer.railFeatures.compactMap { $0 } == [2])
    }

    // MARK: Slot classes

    @Test(arguments: [(MatryoshkaLevel.mid, 1), (.fine, 2)])
    func `reserved slots hold only the newest group`(level: MatryoshkaLevel, group: Int) {
        var stabilizer = Self.stabilizer(.off, level: level)
        stabilizer.update(Self.frame([0: 1.4, 1: 1.3, 4: 0.2, 5: 0.1, 8: 0.05, 9: 0.04]), at: 0)
        let classes = stabilizer.slotClasses
        #expect(classes.prefix(3).allSatisfy { $0 == .reserved(group: group) })
        for index in 0..<3 {
            if let feature = stabilizer.railFeatures[index] { #expect(Self.layout.group(ofFeature: feature) == group) }
        }
        #expect(stabilizer.railFeatures.prefix(3).compactMap { $0 }.count == 2)
        #expect(Set(stabilizer.railFeatures.suffix(2).compactMap { $0 }) == [0, 1])
    }

    @Test func `coarse level opens all five slots to the first group only`() {
        var stabilizer = Self.stabilizer(.off, level: .coarse)
        stabilizer.update(Self.frame([0: 0.2, 4: 1.4, 8: 1.4]), at: 0)
        #expect(stabilizer.slotClasses == Array(repeating: .open(maxGroup: 0), count: 5))
        #expect(stabilizer.railFeatures.compactMap { $0 } == [0])
    }

    @Test func `off equals the raw ranking with reservation`() {
        var stabilizer = Self.stabilizer(.off, level: .fine)
        let sequence: [[Int: Float]] = [
            [0: 0.9, 1: 0.8, 4: 0.7, 8: 0.6, 9: 0.5, 10: 0.4, 11: 0.3],
            [0: 0.1, 1: 0.8, 2: 0.9, 4: 0.7, 8: 0.2, 9: 0.5, 10: 0.6, 11: 0.7],
            [2: 0.3, 5: 1.2, 12: 0.9, 13: 0.8, 14: 0.7],
        ]
        for (step, values) in sequence.enumerated() {
            stabilizer.update(Self.frame(values), at: Double(step))
            let raw = stabilizer.rawScores(Self.frame(values)).filter { $0.value >= StabilizerParameters.off.minimumScore }
            let ranked = raw.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
            let reserved = Array(ranked.filter { Self.layout.group(ofFeature: $0) == 2 }.prefix(3))
            let open = Array(ranked.filter { !reserved.contains($0) }.prefix(2))
            #expect(Set(stabilizer.railFeatures.prefix(3).compactMap { $0 }) == Set(reserved), "step \(step)")
            #expect(Set(stabilizer.railFeatures.suffix(2).compactMap { $0 }) == Set(open), "step \(step)")
        }
    }

    // MARK: Hysteresis

    @Test(arguments: [true, false])
    func `noisy scores keep a full rail fixed, and only because of the hysteresis`(isTuned: Bool) {
        // Mid: reserved slots hold G1 features 4, 5, 6; open slots hold G0 features 0, 1. Challengers 2 (G0)
        // and 7 (G1) wobble around the weakest members without beating them by 1.3x for long. The same
        // noise through Off must move the rail, so the test cannot pass vacuously.
        var stabilizer = Self.stabilizer(isTuned ? .tuned : .off, level: .mid)
        let base: [Int: Float] = [0: 0.5, 1: 0.45, 4: 0.5, 5: 0.45, 6: 0.4]
        var time = Self.run(&stabilizer, base, from: 0, seconds: 2)
        let settled = stabilizer.railFeatures
        #expect(settled.allSatisfy { $0 != nil })
        let start = time
        for step in 0..<300 {
            let wobble: Float = step % 2 == 0 ? 0.12 : -0.12
            var values = base
            values[1] = 0.45 - wobble
            values[2] = 0.4 + wobble
            values[6] = 0.4 - wobble
            values[7] = 0.38 + wobble
            time = Self.run(&stabilizer, values, from: time, seconds: Self.frameInterval)
        }
        #expect(time - start > 9)
        if isTuned {
            #expect(stabilizer.railFeatures == settled, "rail moved under noise")
            #expect(stabilizer.recentRailChanges == 0)
        } else {
            #expect(stabilizer.recentRailChanges > 0, "Off should follow the noise")
        }
    }

    @Test func `a sustained stronger feature replaces the weakest member only after T_enter and T_dwell`() throws {
        // Mid's open class has 2 slots, both filled, so the challenger must replace a member.
        var stabilizer = Self.stabilizer(level: .mid)
        var time = Self.run(&stabilizer, [0: 0.5, 1: 0.4, 4: 0.3], from: 0, seconds: 2)
        #expect(Set(stabilizer.railFeatures.suffix(2).compactMap { $0 }) == [0, 1])
        let challengeStart = time
        var enteredAt: Double?
        while time < challengeStart + 2 {
            time = Self.run(&stabilizer, [0: 0.5, 1: 0.4, 2: 1.2, 4: 0.3], from: time, seconds: Self.frameInterval)
            if enteredAt == nil, stabilizer.railFeatures.contains(2) { enteredAt = time }
        }
        let entered = try #require(enteredAt)
        // The challenger's EMA must first exceed 1.3 x the weakest (0.4), then hold for T_enter.
        #expect(entered - challengeStart >= StabilizerParameters.tuned.enterDuration)
        #expect(!stabilizer.railFeatures.contains(1), "the weakest open member is the one replaced")
        #expect(stabilizer.railFeatures.contains(0))
    }

    @Test func `a member leaves after staying below e_min for T_exit and its slot refills at once`() throws {
        var stabilizer = Self.stabilizer(level: .coarse)
        var time = Self.run(&stabilizer, [0: 0.5, 1: 0.4], from: 0, seconds: 2)
        let slotOfOne = try #require(stabilizer.railFeatures.firstIndex(of: 1))
        let fadeStart = time
        var leftAt: Double?
        while time < fadeStart + 3 {
            time = Self.run(&stabilizer, [0: 0.5, 3: 0.3], from: time, seconds: Self.frameInterval)
            if leftAt == nil, !stabilizer.railFeatures.contains(1) { leftAt = time }
        }
        let left = try #require(leftAt)
        // e decays from 0.4 below 0.01 after tau * ln(40) s, then must stay there T_exit.
        let crossing = StabilizerParameters.tuned.tauRail * log(0.4 / 0.01)
        #expect(left - fadeStart >= crossing + StabilizerParameters.tuned.exitDuration - 2 * Self.frameInterval)
        #expect(stabilizer.railFeatures.contains(3))
        #expect(stabilizer.railFeatures[slotOfOne] == nil || stabilizer.railFeatures[slotOfOne] == 3)
    }

    @Test func `slot positions are stable while members stay`() {
        var stabilizer = Self.stabilizer(level: .coarse)
        var time = Self.run(&stabilizer, [0: 0.3, 1: 0.5, 2: 0.4], from: 0, seconds: 1)
        let positions = stabilizer.railFeatures
        time = Self.run(&stabilizer, [0: 0.5, 1: 0.3, 2: 0.45], from: time, seconds: 3)
        #expect(stabilizer.railFeatures == positions)
    }

    @Test func `level change refills reserved slots at once without counting as a rail change`() {
        var stabilizer = Self.stabilizer(level: .coarse)
        let time = Self.run(&stabilizer, [0: 0.5, 1: 0.4, 8: 0.9, 9: 0.8, 10: 0.7], from: 0, seconds: 2)
        #expect(stabilizer.railFeatures.compactMap { $0 }.allSatisfy { $0 < 4 })
        let changes = stabilizer.recentRailChanges
        stabilizer.setLevel(.fine, at: time)
        #expect(Set(stabilizer.railFeatures.prefix(3).compactMap { $0 }) == [8, 9, 10])
        #expect(Set(stabilizer.railFeatures.suffix(2).compactMap { $0 }).isSubset(of: [0, 1]))
        #expect(stabilizer.recentRailChanges == changes)
        stabilizer.setLevel(.coarse, at: time + 0.1)
        #expect(stabilizer.railFeatures.compactMap { $0 }.allSatisfy { $0 < 4 })
    }

    // MARK: Counters

    @Test func `raw top-5 Jaccard averages consecutive frames over 30 s`() {
        var stabilizer = Self.stabilizer(level: .fine)
        stabilizer.update(Self.frame([0: 0.5, 1: 0.4, 2: 0.3, 3: 0.2, 4: 0.1]), at: 0)
        #expect(stabilizer.meanRawJaccard == nil)
        stabilizer.update(Self.frame([0: 0.5, 1: 0.4, 2: 0.3, 3: 0.2, 4: 0.1]), at: 1)
        stabilizer.update(Self.frame([0: 0.5, 1: 0.4, 2: 0.3, 8: 0.2, 9: 0.1]), at: 2)
        // 1.0 then |{0,1,2}| / |{0,1,2,3,4,8,9}| = 3/7.
        #expect(abs((stabilizer.meanRawJaccard ?? 0) - (1 + 3.0 / 7) / 2) < 1e-12)
        stabilizer.update(Self.frame([0: 0.5, 1: 0.4, 2: 0.3, 8: 0.2, 9: 0.1]), at: 40)
        #expect(stabilizer.meanRawJaccard == 1, "samples older than 30 s are dropped")
    }

    @Test func `rail changes are counted over the last 5 s`() {
        var stabilizer = Self.stabilizer(.off, level: .coarse)
        stabilizer.update(Self.frame([0: 0.5]), at: 0)
        stabilizer.update(Self.frame([0: 0.5, 1: 0.4]), at: 1)
        #expect(stabilizer.recentRailChanges == 2)
        stabilizer.update(Self.frame([0: 0.5, 1: 0.4]), at: 7)
        #expect(stabilizer.recentRailChanges == 0)
    }

    @Test func `layout comes from metadata, including contract 1`() {
        let catalog = TestCatalog.make(layout: .contractV1, interim: true)
        let stabilizer = FeatureStabilizer(catalog: catalog, layout: .contractV1, showUnlabelled: false, level: .mid)
        #expect(stabilizer.slotClasses.prefix(3).allSatisfy { $0 == .reserved(group: 1) })
    }
}
