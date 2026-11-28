import LiveScopeCore
import Testing

struct FeatureColumnTests {
    @Test func `column read uses stride featureCount`() {
        let patches = 4, features = 8
        var z = [Float16](repeating: 0, count: patches * features)
        for patch in 0..<patches {
            for feature in 0..<features {
                z[patch * features + feature] = Float16(patch * 10 + feature)
            }
        }
        let column = z.withUnsafeBufferPointer { FeatureColumn(feature: 5, readingFrom: $0, patchCount: patches, featureCount: features) }
        #expect(column.values == [5, 15, 25, 35])
        #expect(column.maximum == 35)
    }

    @Test func `column at contract size reads the last feature`() {
        let patches = 256, features = 8192
        var z = [Float16](repeating: 0, count: patches * features)
        z[255 * features + 8191] = 2.5
        z[0 * features + 8191] = 1
        let column = z.withUnsafeBufferPointer { FeatureColumn(feature: 8191, readingFrom: $0, patchCount: patches, featureCount: features) }
        #expect(column.values.count == 256)
        #expect(column.values[0] == 1 && column.values[255] == 2.5)
        #expect(column.values[1..<255].allSatisfy { $0 == 0 })
    }

    @Test func `column survives after the source buffer changes`() {
        var z = [Float16](repeating: 1, count: 16)
        let column = z.withUnsafeBufferPointer { FeatureColumn(feature: 0, readingFrom: $0, patchCount: 4, featureCount: 4) }
        z = [Float16](repeating: 9, count: 16)
        #expect(column.values == [1, 1, 1, 1])
        #expect(z[0] == 9)
    }
}
