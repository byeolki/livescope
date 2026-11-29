import Foundation

/// Time-based stabilisation parameters (05 section 5.5). All durations are seconds.
public struct StabilizerParameters: Equatable, Sendable {
    public var tauRail: Double
    public var tauPatch: Double
    public var enterDuration: Double
    public var exitDuration: Double
    public var dwellDuration: Double
    public var minimumScore: Double
    /// A challenger must beat the weakest member by this factor to replace it.
    public var enterRatio: Double

    public init(tauRail: Double, tauPatch: Double, enterDuration: Double, exitDuration: Double, dwellDuration: Double, minimumScore: Double, enterRatio: Double) {
        self.tauRail = tauRail
        self.tauPatch = tauPatch
        self.enterDuration = enterDuration
        self.exitDuration = exitDuration
        self.dwellDuration = dwellDuration
        self.minimumScore = minimumScore
        self.enterRatio = enterRatio
    }

    /// The one shipped preset (starting values, tuned on device in w3).
    public static let tuned = StabilizerParameters(
        tauRail: 0.25, tauPatch: 0.1, enterDuration: 0.3, exitDuration: 0.5, dwellDuration: 1.0, minimumScore: 0.01, enterRatio: 1.3)

    /// Debug "Off": raw ranking with slot reservation. The spec lists no ratio for Off; 1.0 makes the rail
    /// follow the raw ranking exactly, which is what Off is for.
    public static let off = StabilizerParameters(
        tauRail: 0, tauPatch: 0, enterDuration: 0, exitDuration: 0, dwellDuration: 0, minimumScore: 0.005, enterRatio: 1.0)

    /// EMA weight for a step of `dt` seconds with time constant `tau` (1 when `tau` is 0).
    public static func alpha(dt: Double, tau: Double) -> Double {
        tau <= 0 ? 1 : 1 - exp(-max(dt, 0) / tau)
    }
}

/// Which features a rail slot accepts at the current level (05 section 5.3, ADR-026).
public enum RailSlotClass: Hashable, Sendable {
    /// Any eligible feature from groups `0...maxGroup`.
    case open(maxGroup: Int)
    /// Only features of `group`, the newest group visible at the level.
    case reserved(group: Int)

    public func accepts(group: Int) -> Bool {
        switch self {
        case .open(let maxGroup): group <= maxGroup
        case .reserved(let reservedGroup): group == reservedGroup
        }
    }

    /// Slot classes for a rail of `count` slots: all open at the first level; afterwards the first
    /// `reservedCount` slots are reserved for the level's own group and the rest are open.
    public static func classes(at level: MatryoshkaLevel, layout: SlotLayout, count: Int, reservedCount: Int) -> [RailSlotClass] {
        let group = min(level.group, layout.groupCount - 1)
        guard group > 0 else { return Array(repeating: .open(maxGroup: 0), count: count) }
        return (0..<count).map { $0 < reservedCount ? .reserved(group: group) : .open(maxGroup: group) }
    }
}

/// A feature holding a rail slot.
public struct RailMember: Equatable, Sendable {
    public let feature: Int
    /// When it entered the slot, for the dwell rule.
    public let since: Double
}

/// EMA + hysteresis over per-frame feature scores, producing the level-aware rail (05 section 5) and the
/// SC7/SC8 debug counters. Pure value type: feed it frames with timestamps.
public struct FeatureStabilizer: Sendable {
    public static let railCount = 5
    public static let reservedCount = 3
    public static let dropThreshold = 1e-4
    public static let jaccardWindow = 30.0
    public static let changeWindow = 5.0
    public static let rawTopCount = 5

    public let layout: SlotLayout
    public var parameters: StabilizerParameters
    public private(set) var level: MatryoshkaLevel
    /// Slot index to member; positions (and their Map colours) stay while the member stays.
    public private(set) var rail: [RailMember?]
    /// Smoothed scores `e_f` of tracked features.
    public private(set) var scores: [Int: Double] = [:]

    private let eligible: [Bool]
    private let scales: [Double]
    private var lastTime: Double?
    private var belowMinimumSince: [Int: Double] = [:]
    private var challengerSince: [Int: Double] = [:]
    private var previousRawTop: Set<Int>?
    private var jaccardSamples: [(time: Double, value: Double)] = []
    private var changeTimes: [Double] = []

    /// - Parameters:
    ///   - layout: from model metadata (never assumed); groups decide slot classes.
    ///   - eligible: per feature id, from `FeatureCatalog.isEligible`.
    ///   - scales: per feature id, the catalog `scale` (99th-percentile activation).
    public init(layout: SlotLayout, eligible: [Bool], scales: [Double], parameters: StabilizerParameters = .tuned, level: MatryoshkaLevel = .fine) {
        precondition(eligible.count == layout.featureCount && scales.count == layout.featureCount, "per-feature arrays must cover the layout")
        self.layout = layout
        self.eligible = eligible
        self.scales = scales.map { $0 > 0 ? $0 : 1 }
        self.parameters = parameters
        self.level = level
        rail = Array(repeating: nil, count: Self.railCount)
    }

    /// A stabiliser for `catalog` with eligibility per 05 section 5.1.
    public init(catalog: FeatureCatalog, layout: SlotLayout, showUnlabelled: Bool, parameters: StabilizerParameters = .tuned, level: MatryoshkaLevel = .fine) {
        self.init(
            layout: layout,
            eligible: (0..<layout.featureCount).map { catalog.isEligible($0, showUnlabelled: showUnlabelled) },
            scales: catalog.features.map(\.scale), parameters: parameters, level: level)
    }

    public var slotClasses: [RailSlotClass] {
        RailSlotClass.classes(at: level, layout: layout, count: Self.railCount, reservedCount: Self.reservedCount)
    }

    public var railFeatures: [Int?] { rail.map { $0?.feature } }

    // MARK: Frames

    /// Per-frame score of every eligible feature (05 section 5.1): mean over patches of `min(v / scale, 1.5)`,
    /// from the slots of all groups (level eligibility applies when filling the rail).
    public func rawScores(_ frame: FeatureFrame) -> [Int: Double] {
        var sums: [Int: Double] = [:]
        let allSlots = 0..<layout.slotsPerPatch
        for patch in 0..<frame.patchCount {
            for activation in frame.activations(atPatch: patch, slots: allSlots) where eligible[activation.feature] {
                sums[activation.feature, default: 0] += min(Double(activation.value) / scales[activation.feature], 1.5)
            }
        }
        let count = Double(max(frame.patchCount, 1))
        return sums.mapValues { $0 / count }
    }

    /// Feeds one frame analysed at `time` (seconds, monotonic).
    public mutating func update(_ frame: FeatureFrame, at time: Double) {
        let raw = rawScores(frame)
        let alpha = lastTime.map { StabilizerParameters.alpha(dt: time - $0, tau: parameters.tauRail) } ?? 1
        lastTime = time

        for feature in Set(scores.keys).union(raw.keys) {
            let current = scores[feature] ?? 0
            scores[feature] = current + alpha * ((raw[feature] ?? 0) - current)
        }
        let members = Set(railFeatures.compactMap { $0 })
        scores = scores.filter { $0.value >= Self.dropThreshold || members.contains($0.key) }

        recordRawTop(raw, at: time)
        applyExits(at: time)
        fillEmptySlots(at: time, countsAsChange: true)
        applyReplacements(at: time)
        pruneCounters(at: time)
    }

    /// Changes the level: members a slot no longer accepts leave, reserved slots are re-filled from their
    /// group at once (no `T_enter` wait), open slots keep members that are still accepted.
    public mutating func setLevel(_ newLevel: MatryoshkaLevel, at time: Double) {
        guard newLevel != level else { return }
        level = newLevel
        let classes = slotClasses
        for index in rail.indices {
            guard let member = rail[index] else { continue }
            if case .reserved = classes[index] {
                rail[index] = nil
            } else if !classes[index].accepts(group: layout.group(ofFeature: member.feature)) {
                rail[index] = nil
            }
        }
        challengerSince.removeAll()
        belowMinimumSince.removeAll()
        fillEmptySlots(at: time, countsAsChange: false)
    }

    // MARK: Rail rules

    private func score(_ feature: Int) -> Double { scores[feature] ?? 0 }

    private func isCandidate(_ feature: Int, for slotClass: RailSlotClass) -> Bool {
        eligible[feature] && slotClass.accepts(group: layout.group(ofFeature: feature))
    }

    /// The strongest eligible non-member for `slotClass` with `e >= e_min`.
    private func strongestNonMember(for slotClass: RailSlotClass, excluding members: Set<Int>) -> Int? {
        scores
            .filter { !members.contains($0.key) && $0.value >= parameters.minimumScore && isCandidate($0.key, for: slotClass) }
            .max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?
            .key
    }

    private mutating func applyExits(at time: Double) {
        for index in rail.indices {
            guard let member = rail[index] else { continue }
            guard score(member.feature) < parameters.minimumScore else {
                belowMinimumSince[member.feature] = nil
                continue
            }
            let since = belowMinimumSince[member.feature] ?? time
            belowMinimumSince[member.feature] = since
            if time - since >= parameters.exitDuration {
                rail[index] = nil
                belowMinimumSince[member.feature] = nil
                changeTimes.append(time)
            }
        }
    }

    private mutating func fillEmptySlots(at time: Double, countsAsChange: Bool) {
        let classes = slotClasses
        for index in rail.indices where rail[index] == nil {
            let members = Set(railFeatures.compactMap { $0 })
            guard let feature = strongestNonMember(for: classes[index], excluding: members) else { continue }
            rail[index] = RailMember(feature: feature, since: time)
            if countsAsChange { changeTimes.append(time) }
        }
    }

    /// Enter rule: per slot class, the strongest non-member replaces the weakest member once it has beaten it
    /// by `enterRatio` continuously for `T_enter` and the member has dwelt `T_dwell`.
    private mutating func applyReplacements(at time: Double) {
        let classes = slotClasses
        var activeChallengers = Set<Int>()
        for slotClass in Set(classes) {
            for _ in 0..<Self.railCount {
                let indices = classes.indices.filter { classes[$0] == slotClass && rail[$0] != nil }
                guard let weakestIndex = indices.min(by: { score(rail[$0]!.feature) < score(rail[$1]!.feature) }) else { break }
                let weakest = rail[weakestIndex]!
                let members = Set(railFeatures.compactMap { $0 })
                guard let challenger = strongestNonMember(for: slotClass, excluding: members),
                      score(challenger) > parameters.enterRatio * score(weakest.feature)
                else { break }
                activeChallengers.insert(challenger)
                let since = challengerSince[challenger] ?? time
                challengerSince[challenger] = since
                guard time - since >= parameters.enterDuration, time - weakest.since >= parameters.dwellDuration else { break }
                rail[weakestIndex] = RailMember(feature: challenger, since: time)
                challengerSince[challenger] = nil
                changeTimes.append(time)
            }
        }
        challengerSince = challengerSince.filter { activeChallengers.contains($0.key) }
    }

    // MARK: Counters

    private mutating func recordRawTop(_ raw: [Int: Double], at time: Double) {
        let bound = LevelFilter(layout: layout).featureBound(at: level)
        let top = Set(raw.filter { $0.key < bound }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(Self.rawTopCount).map(\.key))
        if let previous = previousRawTop {
            jaccardSamples.append((time, Self.jaccard(previous, top)))
        }
        previousRawTop = top
    }

    private mutating func pruneCounters(at time: Double) {
        jaccardSamples.removeAll { $0.time <= time - Self.jaccardWindow }
        changeTimes.removeAll { $0 <= time - Self.changeWindow }
    }

    public static func jaccard(_ a: Set<Int>, _ b: Set<Int>) -> Double {
        let union = a.union(b)
        return union.isEmpty ? 1 : Double(a.intersection(b).count) / Double(union.count)
    }

    /// SC7 counter: mean raw top-5 Jaccard between consecutive frames over the last 30 s.
    public var meanRawJaccard: Double? {
        jaccardSamples.isEmpty ? nil : jaccardSamples.map(\.value).reduce(0, +) / Double(jaccardSamples.count)
    }

    /// SC8 counter: rail changes in the last 5 s (level changes excluded; the person asked for those).
    public var recentRailChanges: Int { changeTimes.count }
}
