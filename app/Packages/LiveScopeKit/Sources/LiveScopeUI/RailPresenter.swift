import CoreGraphics
import Foundation
import ImageIO
import LiveScopeCore
import LiveScopeRender

/// Turns analysed frames into the rail and the overlay (05 sections 4 and 5): stabiliser, exact columns for
/// the rail and Spotlight features, per-patch smoothing, Map or Spotlight.
public struct RailPresenter {
    public private(set) var stabilizer: FeatureStabilizer
    private var smoother: PatchSmoother
    private let bundle: CatalogBundle
    private var thumbnails: [Int: CGImage?] = [:]

    /// Below this, strength bars are scaled against a floor so one faint feature does not fill its bar.
    static let strengthFloor = 0.05

    public init(bundle: CatalogBundle, layout: SlotLayout, showUnlabelled: Bool = false, parameters: StabilizerParameters = .tuned) {
        self.bundle = bundle
        stabilizer = FeatureStabilizer(catalog: bundle.catalog, layout: layout, showUnlabelled: showUnlabelled, parameters: parameters)
        smoother = PatchSmoother(tau: parameters.tauPatch)
    }

    public var catalog: FeatureCatalog { bundle.catalog }

    /// Feeds one frame; `column` reads a feature's exact column from that frame's `z`.
    /// - Returns: the overlay for the renderer (Spotlight when `spotlightFeature` is set, Map otherwise).
    public mutating func update(
        frame: FeatureFrame, side: Int, at time: Double, spotlightFeature: Int?, column: (Int) -> FeatureColumn?
    ) -> (spotlight: SpotlightOverlay?, map: MapOverlay?) {
        stabilizer.update(frame, at: time)
        let railFeatures = stabilizer.railFeatures
        let wanted = Array(Set(railFeatures.compactMap { $0 } + (spotlightFeature.map { [$0] } ?? [])))
        let smoothed = Dictionary(uniqueKeysWithValues: smoother.update(wanted.compactMap(column), at: time).map { ($0.feature, $0) })

        if let spotlightFeature, let values = smoothed[spotlightFeature] {
            return (SpotlightOverlay(column: values, scale: Float(catalog.features[spotlightFeature].scale), side: side), nil)
        }
        let map = MapOverlay(
            side: side, railColumns: railFeatures.map { $0.flatMap { smoothed[$0] } },
            scales: railFeatures.map { $0.map { catalog.features[$0].scale } })
        return (nil, map)
    }

    /// The rail for display: names, crops and bars relative to the strongest member.
    public mutating func railItems() -> [RailItem?] {
        let features = stabilizer.railFeatures
        let strongest = max(features.compactMap { $0.flatMap { stabilizer.scores[$0] } }.max() ?? 0, Self.strengthFloor)
        return features.map { feature in
            feature.map { id in
                RailItem(
                    feature: id, name: catalog.features[id].displayName(isInterim: catalog.interim),
                    strength: (stabilizer.scores[id] ?? 0) / strongest, thumbnail: thumbnail(id))
            }
        }
    }

    private mutating func thumbnail(_ feature: Int) -> CGImage? {
        if let cached = thumbnails[feature] { return cached }
        let image = bundle.thumbnailData(feature: feature, index: 0).flatMap { data -> CGImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        thumbnails[feature] = image
        return image
    }

    public mutating func setLevel(_ level: MatryoshkaLevel, at time: Double) {
        stabilizer.setLevel(level, at: time)
    }
}
