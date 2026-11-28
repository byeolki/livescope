import CoreGraphics
import LiveScopeCore
import LiveScopeUI

/// One rail chip in the visual-direction mocks.
struct MockRailItem: Identifiable {
    let id: Int
    let name: String
    let strength: Double
    let slot: Int
    let thumbnail: CGImage?
}

/// One inspector row in the S2 mock.
struct MockInspectorRow: Identifiable {
    let id: Int
    let name: String
    let isLabelShown: Bool
    let level: MatryoshkaLevel
    let strength: Double
    let crops: [CGImage]
}

/// Where the device chrome sits in a still (no real safe area exists inside `ImageRenderer`).
struct DeviceInsets {
    let top: CGFloat
    let bottom: CGFloat

    static let phone = DeviceInsets(top: 54, bottom: 34)
    static let mac = DeviceInsets(top: 28, bottom: 12)
}

@MainActor
extension FixtureScene {
    func displayName(_ feature: Int) -> String {
        catalog.features[feature].displayName(isInterim: catalog.interim)
    }

    /// Rail mock: 05 section 5.1 scores from the slots, top 5 at Fine (no stabiliser in w1).
    func railItems(count: Int = Tokens.Rail.chipCount) -> [MockRailItem] {
        var scores: [Int: Double] = [:]
        for patch in 0..<featureFrame.patchCount {
            for activation in featureFrame.activations(atPatch: patch, level: .fine) {
                let feature = catalog.features[activation.feature]
                guard !feature.dense else { continue }
                scores[activation.feature, default: 0] += min(Double(activation.value) / feature.scale, 1.5) / Double(featureFrame.patchCount)
            }
        }
        let ranked = scores.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(count)
        let strongest = ranked.map(\.value).max() ?? 1
        return ranked.enumerated().map { slot, entry in
            MockRailItem(
                id: entry.key, name: displayName(entry.key), strength: entry.value / strongest, slot: slot,
                thumbnail: catalog.features[entry.key].thumbs.first.flatMap(thumbnail))
        }
    }

    /// The patch with the most labelled activations, for the S2 mock.
    var inspectedPatch: Int {
        (0..<featureFrame.patchCount).max { lhs, rhs in
            labelledCount(lhs) == labelledCount(rhs) ? lhs > rhs : labelledCount(lhs) < labelledCount(rhs)
        } ?? 0
    }

    private func labelledCount(_ patch: Int) -> Int {
        featureFrame.activations(atPatch: patch, level: .fine).count { catalog.features[$0.feature].labelShown }
    }

    func inspectorRows(patch: Int, perLevel: Int = 2) -> [MockInspectorRow] {
        let activations = featureFrame.activations(atPatch: patch, level: .fine)
        return MatryoshkaLevel.allCases.flatMap { level in
            activations.filter { $0.group == level.group }
                .sorted { lhs, rhs in
                    Double(lhs.value) / catalog.features[lhs.feature].scale > Double(rhs.value) / catalog.features[rhs.feature].scale
                }
                .prefix(perLevel)
                .map { activation in
                    let feature = catalog.features[activation.feature]
                    return MockInspectorRow(
                        id: activation.feature, name: displayName(activation.feature), isLabelShown: feature.labelShown,
                        level: level, strength: min(Double(activation.value) / feature.scale, 1),
                        crops: feature.thumbs.prefix(2).compactMap(thumbnail))
                }
        }
    }
}
