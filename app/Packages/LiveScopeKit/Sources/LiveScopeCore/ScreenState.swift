/// The screens of 01-product.md section 7.
public enum Screen: String, CaseIterable, Sendable {
    case intro = "S0"
    case live = "S1"
    case inspector = "S2"
    case browser = "S3"
    case featureDetail = "S4"
    case causal = "S5"
    case settings = "S6"
}

/// Every designed state of every screen (01 section 7); the SC10 coverage test enumerates this.
public enum ScreenState: String, CaseIterable, Sendable {
    case introDefault = "S0-default"

    case liveLoadingModel = "S1-loadingModel"
    case liveLive = "S1-live"
    case liveFrozen = "S1-frozen"
    case liveNoFeatures = "S1-noFeatures"
    case liveCameraDenied = "S1-cameraDenied"
    case liveCameraUnavailable = "S1-cameraUnavailable"
    case liveThermalReduced = "S1-thermalReduced"
    case liveThermalPaused = "S1-thermalPaused"
    case liveModelError = "S1-modelError"
    case liveSampleMode = "S1-sampleMode"

    case inspectorDefault = "S2-default"
    case inspectorEmpty = "S2-empty"
    case inspectorFrozenSample = "S2-frozenSample"

    case browserDefault = "S3-default"
    case browserNoResults = "S3-noResults"
    case browserCatalogMissing = "S3-catalogMissing"

    case featureDetailDefault = "S4-default"
    case featureDetailUnlabelled = "S4-unlabelled"
    case featureDetailDense = "S4-dense"

    case causalFrozen = "S5-frozen"
    case causalLive = "S5-live"
    case causalInactive = "S5-inactive"
    case causalComputing = "S5-computing"
    case causalTailError = "S5-tailError"

    case settingsDefault = "S6-default"

    public var screen: Screen {
        let prefix = rawValue.prefix(2)
        return Screen(rawValue: String(prefix))!
    }

    /// The state name after the screen id, e.g. `sampleMode`.
    public var stateName: String { String(rawValue.dropFirst(3)) }

    /// Snapshot reference file name, `<screen>-<state>-<light|dark>.png` (07 section 1).
    public func snapshotFileName(isDark: Bool) -> String {
        "\(rawValue)-\(isDark ? "dark" : "light").png"
    }

    /// Parses a `-livescopeState` argument: either the full id (`S1-live`) or an S1 state name (`live`).
    public init?(launchArgument value: String) {
        if let state = ScreenState(rawValue: value) {
            self = state
        } else if let state = ScreenState(rawValue: "S1-\(value)") {
            self = state
        } else {
            return nil
        }
    }

    /// States allowed to lack a snapshot reference, staged per plan (07 section 1); empty since w3-app T3, so SC10
    /// holds: every state of 01 section 7 has light and dark references.
    public static let pendingStates: Set<ScreenState> = Set(allCases).subtracting(snapshottedStates)

    /// States built and snapshotted so far: the six w1 S1 states, then S1 `frozen` and S2 (w2-app T4), S3 and
    /// S4 (T6), and the remaining S1 states (T7).
    public static let snapshottedStates: Set<ScreenState> = [
        .liveLoadingModel, .liveLive, .liveCameraDenied, .liveCameraUnavailable, .liveModelError, .liveSampleMode,
        .liveFrozen, .inspectorDefault, .inspectorEmpty, .inspectorFrozenSample,
        .browserDefault, .browserNoResults, .browserCatalogMissing,
        .featureDetailDefault, .featureDetailUnlabelled, .featureDetailDense,
        .liveNoFeatures, .liveThermalReduced, .liveThermalPaused,
        .causalFrozen, .causalLive, .causalInactive, .causalComputing, .causalTailError,
        .introDefault, .settingsDefault,
    ]
}
