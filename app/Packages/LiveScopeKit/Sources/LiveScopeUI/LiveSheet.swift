/// Sheets over S1.
public enum LiveSheet: Identifiable, Hashable {
    case browser
    case detail(Int)

    public var id: String {
        switch self {
        case .browser: "browser"
        case .detail(let feature): "detail-\(feature)"
        }
    }
}
