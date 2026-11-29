/// Camera authorisation as the launch flow sees it (mirrors `AVAuthorizationStatus` without importing AVFoundation).
public enum CameraAccess: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
}

/// Where the app opens and what "Start microscope" does (01 F1): the intro on first launch with no permission
/// prompt; the camera prompt only after the person presses Start; later launches straight into S1.
public enum LaunchFlow {
    public enum Screen: Equatable, Sendable {
        /// S0, first launch (or "Show intro again").
        case intro
        /// S1 with the camera starting (access already granted).
        case live
        /// S1 waiting for Start (intro seen, camera never asked).
        case awaitingStart
        /// S1 `cameraDenied`.
        case cameraDenied
    }

    public enum StartAction: Equatable, Sendable {
        /// Show the system camera prompt now: the person just pressed Start.
        case requestAccess
        case startCamera
        case showDenied
    }

    /// The first screen; never asks for the camera.
    public static func initialScreen(hasSeenIntro: Bool, access: CameraAccess) -> Screen {
        guard hasSeenIntro else { return .intro }
        switch access {
        case .authorized: return .live
        case .notDetermined: return .awaitingStart
        case .denied: return .cameraDenied
        }
    }

    /// What pressing "Start microscope" does.
    public static func start(access: CameraAccess) -> StartAction {
        switch access {
        case .notDetermined: .requestAccess
        case .authorized: .startCamera
        case .denied: .showDenied
        }
    }
}

/// S6 settings (01 section 7), persisted by the UI layer.
public struct AppSettings: Equatable, Codable, Sendable {
    public static let overlayStrengthRange: ClosedRange<Double> = 0.3...0.9
    public static let defaultOverlayStrength = 0.6

    public var overlayStrength: Double
    public var showsHUD: Bool
    public var showsUnlabelled: Bool
    public var hasSeenIntro: Bool
    /// Debug builds only: raw ranking instead of the tuned stabiliser (ADR-034).
    public var isStabilisationOff: Bool
    /// Debug builds only: the SC7/SC8 counters as a second HUD line.
    public var showsStabilityCounters: Bool

    /// - Parameter isDebugBuild: the HUD is on by default in debug builds and off in release (01 S1).
    public init(isDebugBuild: Bool) {
        overlayStrength = Self.defaultOverlayStrength
        showsHUD = isDebugBuild
        showsUnlabelled = false
        hasSeenIntro = false
        isStabilisationOff = false
        showsStabilityCounters = false
    }

    private enum CodingKeys: String, CodingKey {
        case overlayStrength, showsHUD, showsUnlabelled, hasSeenIntro, isStabilisationOff, showsStabilityCounters
    }

    /// Settings saved before a key existed decode with that key's default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        overlayStrength = try container.decode(Double.self, forKey: .overlayStrength)
        showsHUD = try container.decode(Bool.self, forKey: .showsHUD)
        showsUnlabelled = try container.decode(Bool.self, forKey: .showsUnlabelled)
        hasSeenIntro = try container.decode(Bool.self, forKey: .hasSeenIntro)
        isStabilisationOff = try container.decodeIfPresent(Bool.self, forKey: .isStabilisationOff) ?? false
        showsStabilityCounters = try container.decodeIfPresent(Bool.self, forKey: .showsStabilityCounters) ?? false
    }

    /// Clamps the overlay strength to the slider range.
    public mutating func setOverlayStrength(_ value: Double) {
        overlayStrength = min(max(value, Self.overlayStrengthRange.lowerBound), Self.overlayStrengthRange.upperBound)
    }
}
