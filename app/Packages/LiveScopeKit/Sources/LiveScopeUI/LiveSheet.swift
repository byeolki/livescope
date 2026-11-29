/// Sheets over S1.
public enum LiveSheet: Identifiable, Hashable {
    case browser
    case detail(Int)
    /// S5 "Change": the current frame's top features.
    case causalPicker

    public var id: String {
        switch self {
        case .browser: "browser"
        case .detail(let feature): "detail-\(feature)"
        case .causalPicker: "causal-picker"
        }
    }
}
