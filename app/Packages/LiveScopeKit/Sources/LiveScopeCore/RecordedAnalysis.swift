import Foundation

/// A frame analysis saved as JSON, so snapshots and `-livescopeState` screens show real model output without
/// running a model (and without depending on `app/Artifacts`).
public struct RecordedAnalysis: Codable, Equatable, Sendable {
    public let saeID: String
    public let inputSize: Int
    public let groups: [Int]
    public let slots: [Int]
    /// Patch-major global ids, `patchCount * slotsPerPatch`.
    public let indices: [Int32]
    public let values: [Float]
    /// Feature with the highest `featureMax` in the frame: the w1 Spotlight choice.
    public let spotlightFeature: Int
    /// Exact `z` columns of selected features, keyed by feature id.
    public let columns: [String: [Float]]

    public init(saeID: String, inputSize: Int, frame: FeatureFrame, spotlightFeature: Int, columns: [FeatureColumn]) {
        self.saeID = saeID
        self.inputSize = inputSize
        groups = frame.layout.groupSizes
        slots = frame.layout.slotsPerGroup
        indices = frame.indices
        values = frame.values
        self.spotlightFeature = spotlightFeature
        self.columns = Dictionary(uniqueKeysWithValues: columns.map { (String($0.feature), $0.values) })
    }

    public var grid: PatchGrid { PatchGrid(inputSize: inputSize) }

    /// The decoded frame. Recorded indices already carry their group offsets.
    public func featureFrame() throws -> FeatureFrame {
        guard let layout = SlotLayout(groupSizes: groups, slotsPerGroup: slots) else {
            throw ContractError.catalogShape("recorded analysis has an invalid slot layout")
        }
        let offsets = layout.groupOffsets
        let groupIndices = (0..<layout.groupCount).map { group in
            let range = layout.slotRange(ofGroup: group)
            return (0..<grid.patchCount).flatMap { patch in
                range.map { indices[patch * layout.slotsPerPatch + $0] - Int32(offsets[group]) }
            }
        }
        return try FeatureFrame(groupIndices: groupIndices, values: values, layout: layout, patchCount: grid.patchCount)
    }

    public func column(_ feature: Int) -> FeatureColumn? {
        columns[String(feature)].map { FeatureColumn(feature: feature, values: $0) }
    }
}
