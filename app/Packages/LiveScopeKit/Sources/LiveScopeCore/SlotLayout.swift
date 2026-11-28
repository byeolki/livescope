/// Matryoshka groups and their top-k slot ranges, read from `livescope.groups` and `livescope.slots`.
///
/// Group `g` covers global feature ids `[groupOffsets[g], groupSizes[g])`; its slots are a contiguous range
/// of the per-patch slot array, in group order (04 section 2.2).
public struct SlotLayout: Equatable, Sendable {
    /// Cumulative Matryoshka prefix sizes, e.g. `[512, 2048, 8192]`.
    public let groupSizes: [Int]
    public let slotsPerGroup: [Int]

    /// Returns nil unless both arrays are non-empty, equally long, strictly increasing prefixes and positive slot counts.
    public init?(groupSizes: [Int], slotsPerGroup: [Int]) {
        guard !groupSizes.isEmpty, groupSizes.count == slotsPerGroup.count,
              slotsPerGroup.allSatisfy({ $0 > 0 }),
              zip(groupSizes, [0] + groupSizes).allSatisfy({ $0 > $1 })
        else { return nil }
        self.groupSizes = groupSizes
        self.slotsPerGroup = slotsPerGroup
    }

    /// The contract-1 layout: 512 / 2,048 / 8,192 with 8 / 8 / 16 slots.
    public static let contractV1 = SlotLayout(groupSizes: [512, 2048, 8192], slotsPerGroup: [8, 8, 16])!

    public var featureCount: Int { groupSizes[groupSizes.count - 1] }
    public var slotsPerPatch: Int { slotsPerGroup.reduce(0, +) }
    public var groupCount: Int { groupSizes.count }

    /// First global feature id of each group.
    public var groupOffsets: [Int] { [0] + groupSizes.dropLast() }

    /// Slot range of group `g` inside a patch's slot array.
    public func slotRange(ofGroup group: Int) -> Range<Int> {
        let start = slotsPerGroup.prefix(group).reduce(0, +)
        return start..<(start + slotsPerGroup[group])
    }

    /// Group that a global feature id belongs to.
    public func group(ofFeature feature: Int) -> Int {
        groupSizes.firstIndex(where: { feature < $0 }) ?? (groupSizes.count - 1)
    }
}
