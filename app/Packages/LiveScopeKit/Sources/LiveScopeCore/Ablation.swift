import Foundation

/// Feature decoder directions `d_f = W_dec[f] / c` in raw residual space, from `decoder.f16` (04 section 4):
/// little-endian float16, row-major `[featureCount, width]`.
public struct DecoderDirections: Sendable {
    public let featureCount: Int
    public let width: Int
    private let values: [Float16]

    public enum LoadError: Error, Equatable {
        case size(expected: Int, actual: Int)
    }

    public init(data: Data, featureCount: Int, width: Int) throws {
        let expected = featureCount * width * MemoryLayout<UInt16>.size
        guard data.count == expected else { throw LoadError.size(expected: expected, actual: data.count) }
        self.featureCount = featureCount
        self.width = width
        values = data.withUnsafeBytes { raw in
            raw.bindMemory(to: UInt16.self).map { Float16(bitPattern: UInt16(littleEndian: $0)) }
        }
    }

    public func direction(_ feature: Int) -> [Float] {
        precondition(feature >= 0 && feature < featureCount, "feature \(feature) outside 0..<\(featureCount)")
        let start = feature * width
        return values[start..<(start + width)].map(Float.init)
    }

    /// Every row has length `1 / c` (unit-norm `W_dec` rows divided by the normalisation scale `c`).
    public var rowLength: Float {
        let row = direction(0)
        return row.reduce(0) { $0 + $1 * $1 }.squareRoot()
    }
}

/// The causal edit (06 section 2): `x'_p = x_p - z_pf * d_f` for every patch token, CLS and registers untouched.
public enum Ablation {
    /// - Parameters:
    ///   - residual: `[tokens * width]`, tokens in contract order (CLS, registers, then patches row-major).
    ///   - patchTokenOffset: index of the first patch token (5: CLS + 4 registers).
    ///   - column: the feature's exact activation per patch (its full `z` column).
    ///   - direction: `d_f`, or a random direction of the same length for the fallback control.
    public static func apply(residual: [Float], width: Int, patchTokenOffset: Int, column: [Float], direction: [Float]) -> [Float] {
        precondition(direction.count == width, "direction has \(direction.count) values, width is \(width)")
        precondition(residual.count >= (patchTokenOffset + column.count) * width, "residual too short for \(column.count) patches")
        var edited = residual
        for (patch, coefficient) in column.enumerated() where coefficient != 0 {
            let base = (patchTokenOffset + patch) * width
            for channel in 0..<width {
                edited[base + channel] -= coefficient * direction[channel]
            }
        }
        return edited
    }
}

/// A deterministic random direction per feature, the control fallback when no comparable feature exists
/// (06 section 3): same length as a decoder row, applied with the feature's own coefficients.
public enum RandomDirection {
    public static func make(feature: Int, width: Int, length: Float) -> [Float] {
        var generator = SplitMix64(seed: 0x4C69_7665_5363_6F70 ^ UInt64(feature))
        var values = [Float](repeating: 0, count: width)
        for index in 0..<width {
            // Box-Muller: a Gaussian vector has a uniformly random direction.
            let u1 = max(generator.nextUnit(), Double.leastNonzeroMagnitude)
            let u2 = generator.nextUnit()
            values[index] = Float((-2 * log(u1)).squareRoot() * cos(2 * .pi * u2))
        }
        let norm = values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return values.map { $0 / norm * length }
    }

    /// SplitMix64 (Steele, Lea and Flood 2014): small, seedable and identical on every platform.
    struct SplitMix64 {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextUnit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    }
}

/// The control row's subject (06 section 3).
public enum ControlChoice: Equatable, Sendable {
    /// A comparable feature: same size and spread within 0.5x-2x.
    case matched(Int)
    /// No feature qualified: a random direction with the feature's own coefficients.
    case randomDirection
}

/// Picks the control from the encoder's per-feature mass and active-patch counts (05 section 8, ADR-038):
/// active, not dense, not `f`, `featureSum` and `featureCount` both within 0.5x-2x of `f`'s, nearest on mass.
public enum ControlPicker {
    public static let window: ClosedRange<Float> = 0.5...2

    public static func pick(for feature: Int, featureSum: [Float], featureCount: [Float], isDense: (Int) -> Bool) -> ControlChoice {
        let mass = featureSum[feature], spread = featureCount[feature]
        guard mass > 0, spread > 0 else { return .randomDirection }
        var best: (feature: Int, distance: Float)?
        for candidate in featureSum.indices where candidate != feature && featureCount[candidate] > 0 {
            let massRatio = featureSum[candidate] / mass
            let spreadRatio = featureCount[candidate] / spread
            guard window.contains(massRatio), window.contains(spreadRatio), !isDense(candidate) else { continue }
            let distance = abs(featureSum[candidate] - mass)
            if best == nil || distance < best!.distance || (distance == best!.distance && candidate < best!.feature) {
                best = (candidate, distance)
            }
        }
        return best.map { .matched($0.feature) } ?? .randomDirection
    }
}

/// Live mode re-picks the control at most every 2 s so its row does not flicker (05 section 8).
public struct ControlHold: Sendable {
    public static let interval = 2.0
    private var current: (feature: Int, choice: ControlChoice, time: Double)?

    public init() {}

    /// The held choice for `feature`, or `pick()` when the feature changed or 2 s passed.
    public mutating func choice(for feature: Int, at time: Double, pick: () -> ControlChoice) -> ControlChoice {
        if let current, current.feature == feature, time - current.time < Self.interval { return current.choice }
        let choice = pick()
        current = (feature, choice, time)
        return choice
    }
}

/// One readout: class probabilities for the original, the feature removed and the control removed.
public struct CausalReadout: Equatable, Sendable {
    public let original: [Float]
    public let ablated: [Float]
    public let control: [Float]
    public let feature: Int
    public let controlChoice: ControlChoice

    public init(original: [Float], ablated: [Float], control: [Float], feature: Int, controlChoice: ControlChoice) {
        self.original = original
        self.ablated = ablated
        self.control = control
        self.feature = feature
        self.controlChoice = controlChoice
    }

    /// Builds the readout from the tail's `logits [3, classes]`, softmaxing each row.
    public init(logits: [Float], classCount: Int, feature: Int, controlChoice: ControlChoice) {
        precondition(logits.count == 3 * classCount, "expected 3 rows of \(classCount) logits")
        let rows = (0..<3).map { Self.softmax(Array(logits[($0 * classCount)..<(($0 + 1) * classCount)])) }
        self.init(original: rows[0], ablated: rows[1], control: rows[2], feature: feature, controlChoice: controlChoice)
    }

    public static func softmax(_ logits: [Float]) -> [Float] {
        guard let peak = logits.max() else { return [] }
        let exps = logits.map { exp($0 - peak) }
        let total = exps.reduce(0, +)
        return exps.map { $0 / total }
    }

    /// The original's top `count` classes, highest first.
    public func topClasses(_ count: Int = 3) -> [Int] {
        original.indices.sorted { original[$0] == original[$1] ? $0 < $1 : original[$0] > original[$1] }.prefix(count).map { $0 }
    }
}

/// What S5 draws in live mode (01 F6.3, 05 section 8): rows pinned to the original's top 3 for at least 1 s,
/// probabilities smoothed with a 250 ms time constant. Frozen mode shows readouts unsmoothed.
public struct ReadoutDisplay: Equatable, Sendable {
    public static let pinDuration = 1.0
    public static let smoothingTau = 0.25

    public private(set) var classes: [Int] = []
    /// Displayed probability per row (original, ablated, control) for `classes`.
    public private(set) var rows: [[Float]] = []
    private var pinnedAt: Double?
    private var lastTime: Double?

    public init() {}

    /// The display for a frozen readout: exact numbers, no smoothing.
    public static func frozen(_ readout: CausalReadout) -> ReadoutDisplay {
        var display = ReadoutDisplay()
        display.classes = readout.topClasses()
        display.rows = [readout.original, readout.ablated, readout.control].map { row in display.classes.map { row[$0] } }
        return display
    }

    /// Feeds a live readout at `time`.
    public mutating func update(_ readout: CausalReadout, at time: Double) {
        let top = readout.topClasses()
        if classes.isEmpty || (top != classes && time - (pinnedAt ?? time) >= Self.pinDuration) {
            let changed = top != classes
            classes = top
            pinnedAt = time
            if changed { rows = [] }
        }
        let targets = [readout.original, readout.ablated, readout.control].map { row in classes.map { row[$0] } }
        guard !rows.isEmpty, let lastTime else {
            rows = targets
            self.lastTime = time
            return
        }
        let alpha = Float(StabilizerParameters.alpha(dt: time - lastTime, tau: Self.smoothingTau))
        rows = zip(rows, targets).map { current, target in zip(current, target).map { $0 + alpha * ($1 - $0) } }
        self.lastTime = time
    }
}
