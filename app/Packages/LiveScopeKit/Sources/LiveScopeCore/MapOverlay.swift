/// The Map overlay (05 section 4): per patch, the rail slot whose feature is strongest there and that strength.
public struct MapOverlay: Equatable, Sendable {
    /// Patch has no active rail feature.
    public static let noSlot: UInt8 = 255

    public let side: Int
    /// Rail slot index (0-4) per patch, `noSlot` where no rail feature is active.
    public let slots: [UInt8]
    /// Strength of that slot's feature per patch, `v / scale` clamped to 0...1.
    public let strengths: [Float]

    public init(side: Int, slots: [UInt8], strengths: [Float]) {
        precondition(slots.count == side * side && strengths.count == side * side, "overlay arrays must cover the grid")
        self.side = side
        self.slots = slots
        self.strengths = strengths
    }

    /// Builds the overlay from the rail's (smoothed) exact columns.
    /// - Parameters:
    ///   - railColumns: one entry per rail slot, nil for an empty slot.
    ///   - scales: the catalog `scale` of each slot's feature, same order.
    public init(side: Int, railColumns: [FeatureColumn?], scales: [Double?]) {
        let count = side * side
        var slots = [UInt8](repeating: Self.noSlot, count: count)
        var strengths = [Float](repeating: 0, count: count)
        for (slot, column) in railColumns.enumerated() {
            guard let column, let scale = scales[slot], scale > 0 else { continue }
            precondition(column.values.count == count, "column has \(column.values.count) values for a \(side)x\(side) grid")
            for patch in 0..<count {
                let strength = min(max(column.values[patch] / Float(scale), 0), 1)
                if strength > 0, strength > strengths[patch] {
                    strengths[patch] = strength
                    slots[patch] = UInt8(slot)
                }
            }
        }
        self.init(side: side, slots: slots, strengths: strengths)
    }
}
