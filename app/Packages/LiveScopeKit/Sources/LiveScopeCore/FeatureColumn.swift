/// One feature's exact activation in every patch, read from `z` at stride `featureCount` (04 section 2.3).
public struct FeatureColumn: Equatable, Sendable {
    public let feature: Int
    /// One value per patch, patch index order.
    public let values: [Float]

    public init(feature: Int, values: [Float]) {
        self.feature = feature
        self.values = values
    }

    /// Copies column `feature` out of a row-major `[patchCount, featureCount]` fp16 buffer.
    /// - Precondition: `feature < featureCount` and the buffer holds at least `patchCount * featureCount` values.
    public init(feature: Int, readingFrom z: UnsafeBufferPointer<Float16>, patchCount: Int, featureCount: Int) {
        precondition(feature >= 0 && feature < featureCount, "feature \(feature) outside 0..<\(featureCount)")
        precondition(z.count >= patchCount * featureCount, "z holds \(z.count) values, needs \(patchCount * featureCount)")
        var column = [Float](repeating: 0, count: patchCount)
        for patch in 0..<patchCount {
            column[patch] = Float(z[patch * featureCount + feature])
        }
        self.init(feature: feature, values: column)
    }

    public var maximum: Float { values.max() ?? 0 }
}
