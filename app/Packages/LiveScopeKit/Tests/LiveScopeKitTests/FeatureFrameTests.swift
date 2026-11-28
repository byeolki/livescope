import LiveScopeCore
import Testing

struct FeatureFrameTests {
    let layout = SlotLayout.contractV1

    /// Two patches; group-local ids encode (patch, slot) so the merge is checkable.
    func makeFrame() throws -> FeatureFrame {
        let patches = 2
        let g0 = (0..<patches * 8).map { Int32($0) }
        let g1 = (0..<patches * 8).map { Int32(100 + $0) }
        let g2 = (0..<patches * 16).map { Int32(1000 + $0) }
        var values = [Float](repeating: 0, count: patches * 32)
        for patch in 0..<patches {
            for slot in 0..<32 {
                values[patch * 32 + slot] = Float(32 - slot)
            }
        }
        values[1 * 32 + 3] = 0
        return try FeatureFrame(groupIndices: [g0, g1, g2], values: values, layout: layout, patchCount: patches)
    }

    @Test func `group offsets 0, 512 and 2048 are added`() throws {
        let frame = try makeFrame()
        #expect(frame.indices[0] == 0)
        #expect(frame.indices[8] == 100 + 512)
        #expect(frame.indices[16] == 1000 + 2048)
        #expect(frame.indices[32 + 0] == 8)
        #expect(frame.indices[32 + 8] == 108 + 512)
        #expect(frame.indices[32 + 31] == 1000 + 31 + 2048)
    }

    @Test func `empty slots are ignored`() throws {
        let frame = try makeFrame()
        let active = frame.activations(atPatch: 1, level: .fine)
        #expect(active.count == 31)
        #expect(!active.contains { $0.feature == 11 })
    }

    @Test(arguments: [(MatryoshkaLevel.coarse, 8), (.mid, 16), (.fine, 32)])
    func `level filter keeps slot prefixes`(level: MatryoshkaLevel, count: Int) throws {
        let frame = try makeFrame()
        #expect(frame.activations(atPatch: 0, level: level).count == count)
        #expect(LevelFilter(layout: layout).slotRange(at: level) == 0..<count)
    }

    @Test func `activations carry their group`() throws {
        let frame = try makeFrame()
        let groups = frame.activations(atPatch: 0, level: .fine).map(\.group)
        #expect(groups == Array(repeating: 0, count: 8) + Array(repeating: 1, count: 8) + Array(repeating: 2, count: 16))
    }

    @Test func `slot layout is read from metadata`() throws {
        let metadata = try ModelMetadata(userDefined: [
            "livescope.contract": "1", "livescope.role": "topk", "livescope.sae_id": "abc",
            "livescope.backbone": "dinov2_vits14_reg", "livescope.layer": "10", "livescope.input_size": "196",
            "livescope.groups": "512,2048,8192", "livescope.slots": "4, 12, 16",
        ])
        #expect(metadata.layout.slotRange(ofGroup: 1) == 4..<16)
        let frame = try FeatureFrame(
            groupIndices: [[Int32](repeating: 1, count: 4), [Int32](repeating: 2, count: 12), [Int32](repeating: 3, count: 16)],
            values: [Float](repeating: 1, count: 32), layout: metadata.layout, patchCount: 1)
        #expect(frame.indices[3] == 1 && frame.indices[4] == 514 && frame.indices[16] == 2051)
        #expect(frame.activations(atPatch: 0, level: .coarse).count == 4)
    }

    @Test func `mismatched shapes throw`() {
        #expect(throws: FeatureFrame.DecodingError.shapeMismatch(name: "values", expected: 32, actual: 31)) {
            try FeatureFrame(groupIndices: [[Int32](repeating: 0, count: 8), [Int32](repeating: 0, count: 8), [Int32](repeating: 0, count: 16)],
                             values: [Float](repeating: 0, count: 31), layout: layout, patchCount: 1)
        }
    }

    @Test func `metadata without a key names it`() {
        #expect(throws: ModelMetadataError.missingKey("livescope.sae_id")) {
            try ModelMetadata(userDefined: [
                "livescope.contract": "1", "livescope.role": "encoder", "livescope.backbone": "dinov2_vits14_reg",
                "livescope.layer": "10", "livescope.input_size": "224", "livescope.groups": "512,2048,8192",
                "livescope.slots": "8,8,16",
            ])
        }
    }
}
