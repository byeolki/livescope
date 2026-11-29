import LiveScopeCore
import LiveScopeEngine
import SwiftUI

/// The debug HUD (01 S1): one tiny mono line of fps, model p50/p95 and thermal state in a corner of the image; the
/// SC7/SC8 counters add a second line only when their debug setting is on.
struct HUDView: View {
    let statistics: EngineStatistics
    var isInterimCatalog = false
    /// Debug builds with the counters setting on: the SC7 and SC8 counters (05 section 5.5).
    var counters: StabilityCounters?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(Self.text(for: statistics, isInterimCatalog: isInterimCatalog))
            if let counters { Text(Self.text(for: counters)) }
        }
        .font(Tokens.TypeScale.hud)
        .foregroundStyle(Palette.glassSecondaryText)
        .padding(.horizontal, Tokens.Space.xxs + 2)
        .padding(.vertical, 2)
        .glassPanel(cornerRadius: 4)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    static func text(for counters: StabilityCounters) -> String {
        let jaccard = counters.meanRawJaccard.map { String(format: "%.2f", $0) } ?? "–"
        return "Jaccard \(jaccard) (30 s) · rail changes \(counters.recentRailChanges) / 5 s"
    }

    static func text(for statistics: EngineStatistics, isInterimCatalog: Bool = false) -> String {
        let fps = String(format: "%.0f fps", statistics.framesPerSecond)
        let model: String
        if let p50 = statistics.modelP50, let p95 = statistics.modelP95 {
            model = String(format: "model %.1f / %.1f ms", p50, p95)
        } else {
            model = "model – ms"
        }
        var parts = [fps, model, statistics.thermal.title]
        if isInterimCatalog { parts.append("interim catalog") }
        return parts.joined(separator: " · ")
    }
}
