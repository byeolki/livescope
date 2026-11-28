/// Device thermal state, mirrored from `ProcessInfo.ThermalState` so Core stays platform-free.
public enum ThermalLevel: Int, Sendable, Comparable, CaseIterable {
    case nominal, fair, serious, critical

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        }
    }
}

/// How often the engine analyses camera frames.
public enum InferenceRate: Equatable, Sendable {
    case everyFrame
    case everySecondFrame
    case paused
}

/// Thermal policy of 05 section 3: `.serious` halves the rate (S1 `thermalReduced`), `.critical` pauses
/// inference (`thermalPaused`), `.fair` or better runs at full rate.
public enum ThermalPolicy {
    public static func rate(for level: ThermalLevel) -> InferenceRate {
        switch level {
        case .nominal, .fair: .everyFrame
        case .serious: .everySecondFrame
        case .critical: .paused
        }
    }
}

/// Decides per arriving frame whether to analyse it under an `InferenceRate`.
public struct FrameGate: Equatable, Sendable {
    public var rate: InferenceRate
    private var skipNext = false

    public init(rate: InferenceRate = .everyFrame) {
        self.rate = rate
    }

    public mutating func admit() -> Bool {
        switch rate {
        case .everyFrame:
            return true
        case .paused:
            return false
        case .everySecondFrame:
            defer { skipNext.toggle() }
            return !skipNext
        }
    }
}
