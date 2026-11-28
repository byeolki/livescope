import LiveScopeCore
import LiveScopeEngine
import SwiftUI

/// The HUD text line under the top bar (01 S1): fps, model p50/p95, thermal state.
struct HUDView: View {
    let statistics: EngineStatistics
    var isInterimCatalog = false

    var body: some View {
        Text(Self.text(for: statistics, isInterimCatalog: isInterimCatalog))
            .font(.caption.monospacedDigit())
            .foregroundStyle(Palette.overCameraSecondaryText)
            .accessibilityLabel(Self.text(for: statistics, isInterimCatalog: isInterimCatalog))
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
