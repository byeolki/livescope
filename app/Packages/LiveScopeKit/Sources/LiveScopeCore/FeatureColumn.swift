/// One feature's exact activation in every patch, read from `z` at stride `featureCount` (04 section 2.3).
public struct FeatureColumn: Equatable, Sendable {
    public let feature: Int
    /// One value per patch, patch index order.
    public let values: [Float]

    public init(feature: Int, values: [Float]) {
        self.feature = feature
        self.values = values
    }

    /// Copies column `feature` out of a `[patchCount, featureCount]` fp16 buffer.
    /// - Parameter patchStride: elements between consecutive patches; `featureCount` when densely packed,
    ///   larger when Core ML pads rows.
    /// - Precondition: `feature < featureCount` and the buffer covers the last patch's row.
    public init(feature: Int, readingFrom z: UnsafeBufferPointer<Float16>, patchCount: Int, featureCount: Int, patchStride: Int? = nil) {
        let stride = patchStride ?? featureCount
        precondition(feature >= 0 && feature < featureCount, "feature \(feature) outside 0..<\(featureCount)")
        precondition(z.count >= (patchCount - 1) * stride + featureCount, "z holds \(z.count) values, too few for \(patchCount) patches")
        var column = [Float](repeating: 0, count: patchCount)
        for patch in 0..<patchCount {
            column[patch] = Float(z[patch * stride + feature])
        }
        self.init(feature: feature, values: column)
    }

    public var maximum: Float { values.max() ?? 0 }
}
