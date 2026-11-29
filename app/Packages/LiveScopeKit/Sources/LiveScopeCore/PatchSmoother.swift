/// Per-patch EMA of the overlay features' exact columns (05 section 5.4): `h_pf += alpha_h * (v_pf - h_pf)`.
/// Only the features passed in a frame are kept, so at most the Spotlight and rail features are smoothed.
public struct PatchSmoother: Sendable {
    public var tau: Double
    private var smoothed: [Int: [Float]] = [:]
    private var lastTime: Double?

    public init(tau: Double = StabilizerParameters.tuned.tauPatch) {
        self.tau = tau
    }

    /// Smooths `columns` for a frame at `time`; a feature seen for the first time starts at its raw column.
    public mutating func update(_ columns: [FeatureColumn], at time: Double) -> [FeatureColumn] {
        let alpha = Float(lastTime.map { StabilizerParameters.alpha(dt: time - $0, tau: tau) } ?? 1)
        lastTime = time
        var next: [Int: [Float]] = [:]
        let result = columns.map { column -> FeatureColumn in
            guard let previous = smoothed[column.feature], previous.count == column.values.count else {
                next[column.feature] = column.values
                return column
            }
            let values = zip(previous, column.values).map { $0 + alpha * ($1 - $0) }
            next[column.feature] = values
            return FeatureColumn(feature: column.feature, values: values)
        }
        smoothed = next
        return result
    }

    public mutating func reset() {
        smoothed.removeAll()
        lastTime = nil
    }
}
