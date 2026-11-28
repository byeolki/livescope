import Foundation

/// S3's level filter: one group at a time, or all of them.
public enum BrowserLevelFilter: Hashable, Sendable, CaseIterable {
    case all
    case level(MatryoshkaLevel)

    public static let allCases: [BrowserLevelFilter] = [.all] + MatryoshkaLevel.allCases.map { .level($0) }

    public var title: String {
        switch self {
        case .all: "All"
        case .level(let level): level.title
        }
    }

    func accepts(group: Int) -> Bool {
        switch self {
        case .all: true
        case .level(let level): level.group == group
        }
    }
}

/// One S3 row.
public struct BrowserRow: Equatable, Sendable, Identifiable {
    public var id: Int { feature }
    public let feature: Int
    public let name: String
    public let level: MatryoshkaLevel
    public let isLabelShown: Bool
    /// "in 3% of patches" (01 section 7, S3).
    public let frequencyText: String
}

/// S3 Feature browser rules (01 F5, section 7).
public enum FeatureBrowser {
    /// Matching rows, most frequent first. Dead features never appear; dense ones do (S4 has a `dense` state).
    /// - Parameters:
    ///   - query: case-insensitive substring of the displayed name; `#1234` or `1234` also finds that id.
    ///   - showUnlabelled: include hidden labels (shown as "Feature #id"); forced on for an interim catalog.
    public static func rows(catalog: FeatureCatalog, query: String, filter: BrowserLevelFilter, showUnlabelled: Bool) -> [BrowserRow] {
        let includeUnlabelled = showUnlabelled || catalog.interim
        let needle = query.trimmingCharacters(in: .whitespaces)
        let idQuery = Int(needle.hasPrefix("#") ? String(needle.dropFirst()) : needle)
        return catalog.features
            .filter { feature in
                guard !catalog.isDead(feature.id), filter.accepts(group: feature.group) else { return false }
                guard includeUnlabelled || feature.labelShown else { return false }
                guard !needle.isEmpty else { return true }
                if let idQuery, idQuery == feature.id { return true }
                return feature.displayName(isInterim: catalog.interim).localizedCaseInsensitiveContains(needle)
            }
            .sorted { $0.frequency == $1.frequency ? $0.id < $1.id : $0.frequency > $1.frequency }
            .map { feature in
                BrowserRow(
                    feature: feature.id, name: feature.displayName(isInterim: catalog.interim),
                    level: MatryoshkaLevel(rawValue: min(feature.group, MatryoshkaLevel.fine.rawValue)) ?? .fine,
                    isLabelShown: feature.labelShown && !catalog.interim, frequencyText: frequencyText(feature.frequency))
            }
    }

    /// How often a feature fires, in plain words.
    public static func frequencyText(_ frequency: Double) -> String {
        let percent = frequency * 100
        if percent < 1 { return "in under 1% of patches" }
        return "in \(Int(percent.rounded()))% of patches"
    }

    /// S3 `noResults` copy.
    public static func noResultsMessage(query: String) -> String {
        "No feature matches '\(query)'."
    }
}

/// S4 Feature detail copy (01 section 7, S4; confidence grid in 03 section 8.3).
public enum FeatureDetailCopy {
    public static let unlabelledTitle = "No reliable label yet"
    public static let denseNote = "Fires on most images; not shown in the live rail"
    public static let unlabelledExamplesNote = "These are the image patches that activate this feature most. Its label did not pass the checks."
    /// When a feature's tier stores no crops.
    public static let noExamplesNote = "No example patches are stored for this feature, and its label did not pass the checks."

    /// The confidence line: the two-trial balanced accuracy on 16 held-out examples and 16 look-alikes.
    public static func confidence(for feature: FeatureCatalog.Feature) -> String? {
        if feature.labelSource == .manual { return "Label checked by hand" }
        guard feature.labelShown, let confidence = feature.confidence else { return nil }
        return "Label checked on 16 held-out examples and 16 look-alikes: \(Int((confidence * 100).rounded()))% right"
    }

    /// Crops S4 shows: the catalog tier (`thumbTiers.shown` for shown labels, `.other` otherwise).
    public static func cropLimit(for feature: FeatureCatalog.Feature, catalog: FeatureCatalog) -> Int {
        feature.labelShown ? catalog.thumbTiers.shown : catalog.thumbTiers.other
    }

    public static func strengthText(scale: Double) -> String {
        String(format: "%.1f", scale)
    }
}
