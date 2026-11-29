/// The three zoom levels of the S1 level control (01 F4).
public enum MatryoshkaLevel: Int, CaseIterable, Sendable, Comparable {
    case coarse = 0
    case mid = 1
    case fine = 2

    /// Index of the newest group visible at this level.
    public var group: Int { rawValue }

    public var title: String {
        switch self {
        case .coarse: "Coarse"
        case .mid: "Mid"
        case .fine: "Fine"
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Eligibility by level: a level keeps the slots of every group up to and including its own (05 section 7).
public struct LevelFilter: Equatable, Sendable {
    public let layout: SlotLayout

    public init(layout: SlotLayout) {
        self.layout = layout
    }

    /// Slot range kept at `level`, e.g. 0..<26, 0..<41 and 0..<48 with contract 2's 26 / 15 / 7 slots.
    public func slotRange(at level: MatryoshkaLevel) -> Range<Int> {
        0..<layout.slotRange(ofGroup: min(level.group, layout.groupCount - 1)).upperBound
    }

    /// Feature ids below this bound are eligible at `level`.
    public func featureBound(at level: MatryoshkaLevel) -> Int {
        layout.groupSizes[min(level.group, layout.groupCount - 1)]
    }
}
