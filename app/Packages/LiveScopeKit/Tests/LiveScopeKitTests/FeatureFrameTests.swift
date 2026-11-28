import LiveScopeCore
import Testing

/// Slot decoding on contract 2's layout (26 / 15 / 7); every count is derived from the layout.
struct FeatureFrameTests {
    let layout = SlotLayout.contract2

    /// Two patches; group-local ids encode (patch, slot) so the merge is checkable. Values descend per patch
    /// across all slots, and patch 1's slot 3 is empty.
    func makeFrame() throws -> FeatureFrame {
        let patches = 2
        let groupIndices = (0..<layout.groupCount).map { group in
            (0..<patches * layout.slotsPerGroup[group]).map { Int32(group * 100 + $0) }
        }
        let width = layout.slotsPerPatch
        var values = [Float](repeating: 0, count: patches * width)
        for patch in 0..<patches {
            for slot in 0..<width {
                values[patch * width + slot] = Float(width - slot)
            }
        }
        values[1 * width + 3] = 0
        return try FeatureFrame(groupIndices: groupIndices, values: values, layout: layout, patchCount: patches)
    }

    @Test func `group offsets 0, 512 and 2048 are added in each group's slot range`() throws {
        let frame = try makeFrame()
        let width = layout.slotsPerPatch
        for group in 0..<layout.groupCount {
            let range = layout.slotRange(ofGroup: group)
            let offset = Int32(layout.groupOffsets[group])
            #expect(frame.indices[range.lowerBound] == Int32(group * 100) + offset)
            // Patch 1 continues where patch 0's group-local ids stopped.
            #expect(frame.indices[width + range.lowerBound] == Int32(group * 100 + layout.slotsPerGroup[group]) + offset)
            #expect(frame.indices[width + range.upperBound - 1] == Int32(group * 100 + 2 * layout.slotsPerGroup[group] - 1) + offset)
        }
        #expect(layout.groupOffsets == [0, 512, 2048])
    }

    @Test func `empty slots are ignored`() throws {
        let frame = try makeFrame()
        let active = frame.activations(atPatch: 1, level: .fine)
        #expect(active.count == layout.slotsPerPatch - 1)
        #expect(!active.contains { $0.feature == Int(frame.indices[layout.slotsPerPatch + 3]) })
    }

    @Test func `level filter keeps slot prefixes 0..<26, 0..<41 and 0..<48`() throws {
        let frame = try makeFrame()
        let filter = LevelFilter(layout: layout)
        for (level, upper) in [(MatryoshkaLevel.coarse, 26), (.mid, 41), (.fine, 48)] {
            #expect(filter.slotRange(at: level) == 0..<upper)
            #expect(frame.activations(atPatch: 0, level: level).count == upper)
        }
    }

    @Test func `activations carry their group`() throws {
        let frame = try makeFrame()
        let groups = frame.activations(atPatch: 0, level: .fine).map(\.group)
        let expected = (0..<layout.groupCount).flatMap { Array(repeating: $0, count: layout.slotsPerGroup[$0]) }
        #expect(groups == expected)
    }

    @Test func `slot layout is read from metadata`() throws {
        let metadata = try ModelMetadata(userDefined: [
            "livescope.contract": "2", "livescope.role": "topk", "livescope.sae_id": "abc",
            "livescope.backbone": "dinov2_vits14_reg", "livescope.layer": "10", "livescope.input_size": "196",
            "livescope.groups": "512,2048,8192", "livescope.slots": "26, 15, 7",
        ])
        #expect(metadata.layout == layout)
        #expect(metadata.layout.slotRange(ofGroup: 1) == 26..<41)
        let frame = try FeatureFrame(
            groupIndices: (0..<3).map { [Int32](repeating: Int32($0 + 1), count: metadata.layout.slotsPerGroup[$0]) },
            values: [Float](repeating: 1, count: metadata.layout.slotsPerPatch), layout: metadata.layout, patchCount: 1)
        #expect(frame.indices[25] == 1 && frame.indices[26] == 514 && frame.indices[41] == 2051)
        #expect(frame.activations(atPatch: 0, level: .coarse).count == 26)
    }

    @Test func `mismatched shapes throw`() {
        let width = layout.slotsPerPatch
        #expect(throws: FeatureFrame.DecodingError.shapeMismatch(name: "values", expected: width, actual: width - 1)) {
            try FeatureFrame(
                groupIndices: layout.slotsPerGroup.map { [Int32](repeating: 0, count: $0) },
                values: [Float](repeating: 0, count: width - 1), layout: layout, patchCount: 1)
        }
    }

    @Test func `metadata without a key names it`() {
        #expect(throws: ModelMetadataError.missingKey("livescope.sae_id")) {
            try ModelMetadata(userDefined: [
                "livescope.contract": "2", "livescope.role": "encoder", "livescope.backbone": "dinov2_vits14_reg",
                "livescope.layer": "10", "livescope.input_size": "224", "livescope.groups": "512,2048,8192",
                "livescope.slots": "26,15,7",
            ])
        }
    }
}
