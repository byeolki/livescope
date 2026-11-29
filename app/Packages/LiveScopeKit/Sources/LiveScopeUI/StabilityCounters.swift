/// SC7 and SC8 debug counters from the stabiliser (05 section 5.5): raw top-5 Jaccard over the last 30 s and
/// rail changes in the last 5 s.
public struct StabilityCounters: Equatable, Sendable {
    public let meanRawJaccard: Double?
    public let recentRailChanges: Int

    public init(meanRawJaccard: Double?, recentRailChanges: Int) {
        self.meanRawJaccard = meanRawJaccard
        self.recentRailChanges = recentRailChanges
    }
}

/// S1 lines that are not their own phase (01 section 7): they can overlap with `live` or `sampleMode`.
public enum ThermalNotice: Equatable, Sendable {
    /// `.serious`: every second frame (S1 `thermalReduced`).
    case reduced
    /// `.critical`: inference paused (S1 `thermalPaused`).
    case paused

    public var text: String {
        switch self {
        case .reduced: "Running slower to keep the phone cool"
        case .paused: "Paused while the phone cools down"
        }
    }
}

/// S1 `noFeatures` copy and timing.
public enum NoFeaturesNotice {
    public static let text = "Nothing stands out here. Point the camera at objects or textures."
    /// The rail must be empty this long before the line shows.
    public static let delay = 1.0
}
