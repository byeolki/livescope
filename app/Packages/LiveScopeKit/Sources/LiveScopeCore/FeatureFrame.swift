/// One frame's decoded top-k output: global feature ids and values per patch slot (04 section 2.2).
///
/// Slots are laid out per patch in group order (G0, G1, G2); each group's range is sorted descending and a
/// value of 0 marks an empty slot whose id is meaningless.
public struct FeatureFrame: Equatable, Sendable {
    public let layout: SlotLayout
    public let patchCount: Int
    /// Global ids, `patchCount * layout.slotsPerPatch`, patch-major.
    public let indices: [Int32]
    /// Activations matching `indices`.
    public let values: [Float]

    /// One active slot of a patch.
    public struct Activation: Equatable, Sendable {
        public let feature: Int
        public let value: Float
        public let group: Int
    }

    public enum DecodingError: Error, Equatable, Sendable {
        case groupCountMismatch(expected: Int, actual: Int)
        case shapeMismatch(name: String, expected: Int, actual: Int)
    }

    /// Builds a frame from the top-k model's group-local index tensors and the concatenated values.
    /// - Parameters:
    ///   - groupIndices: one array per group, `patchCount * slotsPerGroup[g]` group-local ids, patch-major.
    ///   - values: `patchCount * slotsPerPatch` values, patch-major, groups concatenated per patch.
    /// - Throws: `DecodingError` when the arrays do not match the layout.
    public init(groupIndices: [[Int32]], values: [Float], layout: SlotLayout, patchCount: Int) throws(DecodingError) {
        guard groupIndices.count == layout.groupCount else {
            throw .groupCountMismatch(expected: layout.groupCount, actual: groupIndices.count)
        }
        let slotsPerPatch = layout.slotsPerPatch
        guard values.count == patchCount * slotsPerPatch else {
            throw .shapeMismatch(name: "values", expected: patchCount * slotsPerPatch, actual: values.count)
        }
        for (group, ids) in groupIndices.enumerated() where ids.count != patchCount * layout.slotsPerGroup[group] {
            throw .shapeMismatch(name: "indices_g\(group)", expected: patchCount * layout.slotsPerGroup[group], actual: ids.count)
        }

        var merged = [Int32](repeating: 0, count: patchCount * slotsPerPatch)
        let offsets = layout.groupOffsets.map(Int32.init)
        for group in 0..<layout.groupCount {
            let width = layout.slotsPerGroup[group]
            let slotStart = layout.slotRange(ofGroup: group).lowerBound
            let ids = groupIndices[group]
            let offset = offsets[group]
            for patch in 0..<patchCount {
                let source = patch * width
                let target = patch * slotsPerPatch + slotStart
                for slot in 0..<width {
                    merged[target + slot] = ids[source + slot] &+ offset
                }
            }
        }
        self.layout = layout
        self.patchCount = patchCount
        self.indices = merged
        self.values = values
    }

    /// Active slots of `patch` inside `slotRange`, in slot order; empty slots are skipped.
    public func activations(atPatch patch: Int, slots slotRange: Range<Int>) -> [Activation] {
        let base = patch * layout.slotsPerPatch
        var result: [Activation] = []
        for slot in slotRange where values[base + slot] > 0 {
            let feature = Int(indices[base + slot])
            result.append(Activation(feature: feature, value: values[base + slot], group: layout.group(ofFeature: feature)))
        }
        return result
    }

    /// Active slots of `patch` eligible at `level`.
    public func activations(atPatch patch: Int, level: MatryoshkaLevel) -> [Activation] {
        activations(atPatch: patch, slots: LevelFilter(layout: layout).slotRange(at: level))
    }

    /// Where `feature` fires: its top-k value at each patch divided by `scale` and clamped to 0...1, 0 where it is
    /// not among the patch's active slots. Drives the dot mini-maps of S2-S5.
    public func firing(of feature: Int, scale: Float) -> [Float] {
        precondition(scale > 0, "scale must be positive")
        let width = layout.slotsPerPatch
        return (0..<patchCount).map { patch in
            let base = patch * width
            guard let slot = (0..<width).first(where: { indices[base + $0] == Int32(feature) && values[base + $0] > 0 }) else { return 0 }
            return min(values[base + slot] / scale, 1)
        }
    }
}
