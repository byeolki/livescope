import LiveScopeCore

/// A debug capture path: `-livescopeScenario "sample=0;level=mid;then=inspect"` runs the real models on a sample
/// photo and opens one screen, so composed screenshots need no UI automation and no camera.
public struct CaptureScenario: Equatable, Sendable {
    public enum Step: String, Sendable {
        /// Freeze and inspect the patch with the most rows.
        case inspect
        /// Open S3.
        case browser
        /// Open S4 for the strongest labelled feature in view.
        case detail
        /// Freeze and open S5 for the strongest rail feature.
        case ablate
    }

    public var sampleIndex = 0
    public var level: MatryoshkaLevel = .fine
    public var then: Step?
    /// Open this screen state on the real analysis (QA captures); applied instead of `then`.
    public var state: ScreenState?
    /// S3: the search text the browser opens with.
    public var query: String?
    /// S5 (and S4): the feature to show, by its label, among the features active in the frame.
    public var featureLabel: String?

    /// Parses `-livescopeScenario <key=value;...>`; nil when the argument is absent.
    public init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "-livescopeScenario"), arguments.indices.contains(index + 1) else { return nil }
        for pair in arguments[index + 1].split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            switch parts[0] {
            case "sample": sampleIndex = Int(parts[1]) ?? 0
            case "level": level = MatryoshkaLevel.allCases.first { $0.title.lowercased() == parts[1].lowercased() } ?? .fine
            case "then": then = Step(rawValue: parts[1])
            case "state": state = ScreenState(launchArgument: parts[1])
            case "query": query = parts[1]
            case "feature": featureLabel = parts[1]
            default: continue
            }
        }
    }
}

/// A failure forced at launch for QA (`-livescopeFault <name>`), so the error screens run their real code paths.
public enum LaunchFault: String, Sendable {
    /// The vision model is not in the bundle: S1 `modelError`.
    case modelMissing
    /// The feature catalog is not in the bundle: model loading fails and S3 shows `catalogMissing`.
    case catalogMissing
    /// The decoder directions cannot be read: S5 shows `tailError`.
    case decoderMissing

    public init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "-livescopeFault"), arguments.indices.contains(index + 1) else { return nil }
        self.init(rawValue: arguments[index + 1])
    }
}
