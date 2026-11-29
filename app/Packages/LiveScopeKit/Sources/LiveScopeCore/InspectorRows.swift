/// One S2 inspector row: an active feature at the tapped patch (01 section 7, S2).
public struct InspectorRow: Equatable, Sendable, Identifiable {
    public var id: Int { feature }
    public let feature: Int
    public let group: Int
    public let name: String
    /// Filled dot: the label passed checks; hollow: a hidden label shown because "Show unlabelled" is on.
    public let isLabelShown: Bool
    /// Activation over the feature's `scale`, clamped to 0...1 for the bar.
    public let strength: Double
}

/// Builds the inspector rows for a patch.
public enum InspectorRows {
    /// Rows for `patch`: its active slots at `level` (cumulative over groups), eligible features only, grouped by
    /// group and sorted by `v / scale` within each group.
    public static func make(frame: FeatureFrame, patch: Int, level: MatryoshkaLevel, catalog: FeatureCatalog, showUnlabelled: Bool) -> [InspectorRow] {
        frame.activations(atPatch: patch, level: level)
            .filter { isListed($0.feature, catalog: catalog, showUnlabelled: showUnlabelled) }
            .map { activation in
                let entry = catalog.features[activation.feature]
                return InspectorRow(
                    feature: activation.feature, group: activation.group,
                    name: entry.displayName(isInterim: catalog.interim), isLabelShown: entry.labelShown && !catalog.interim,
                    strength: min(max(Double(activation.value) / entry.scale, 0), 1))
            }
            .sorted { $0.group == $1.group ? ($0.strength == $1.strength ? $0.feature < $1.feature : $0.strength > $1.strength) : $0.group < $1.group }
    }

    /// The inspector lists dense features too (unlike the rail); hidden labels only with "Show unlabelled" or an
    /// interim catalog.
    static func isListed(_ feature: Int, catalog: FeatureCatalog, showUnlabelled: Bool) -> Bool {
        guard !catalog.isDead(feature) else { return false }
        return catalog.interim || showUnlabelled || catalog.features[feature].labelShown
    }

    /// S2 `empty` copy (01 section 7).
    public static func emptyMessage(level: MatryoshkaLevel) -> String {
        level < .fine ? "No feature is active on this patch at this level. Try Fine." : "No feature is active on this patch."
    }
}
