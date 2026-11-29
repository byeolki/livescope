import CoreVideo
import LiveScopeCore

/// The exact heatmap of one feature, normalised to 0...1 by the feature's catalog `scale` (05 section 4).
public struct SpotlightOverlay: Equatable, Sendable {
    public let feature: Int
    /// `side * side` values in patch order, already clamped to 0...1.
    public let values: [Float]
    public let side: Int

    /// - Parameter scale: the feature's 99th-percentile activation; values at or above it saturate.
    public init(column: FeatureColumn, scale: Float, side: Int) {
        precondition(column.values.count == side * side, "column has \(column.values.count) values for a \(side)x\(side) grid")
        precondition(scale > 0, "scale must be positive")
        feature = column.feature
        values = column.values.map { min(max($0 / scale, 0), 1) }
        self.side = side
    }

    /// The strongest patch and its value, where the Spotlight callout is pinned; nil when nothing is active.
    public var peak: (patch: Int, value: Float)? {
        guard let index = values.indices.max(by: { values[$0] < values[$1] }), values[index] > 0 else { return nil }
        return (index, values[index])
    }
}

/// What is drawn over the analysed square.
public enum OverlayLayer: Equatable, Sendable {
    case none
    case spotlight(SpotlightOverlay)
    case map(MapOverlay)
}

/// An overlay change in progress (01 F4: 200 ms cross-fade on level or mode change, 150 ms under Reduce Motion).
public struct OverlayCrossFade: Equatable, Sendable {
    public let from: OverlayLayer
    /// 0 shows `from`, 1 the content's own overlay; already eased.
    public let progress: Float

    public init(from: OverlayLayer, progress: Float) {
        self.from = from
        self.progress = min(max(progress, 0), 1)
    }
}

/// Everything one frame draw needs: the analysed camera buffer and its overlay.
public struct FrameContent: @unchecked Sendable {
    // The pixel buffer is read-only once captured.
    public let pixelBuffer: CVPixelBuffer
    public let isMirrored: Bool
    public let spotlight: SpotlightOverlay?
    /// Drawn when no Spotlight is set (Map is the default mode, 01 F2).
    public let map: MapOverlay?
    public let overlayStrength: Float
    public let crossFade: OverlayCrossFade?

    public static let defaultOverlayStrength: Float = 0.6

    /// The overlay this content draws: Spotlight when set, else Map.
    public var overlay: OverlayLayer {
        if let spotlight { return .spotlight(spotlight) }
        if let map { return .map(map) }
        return .none
    }

    /// The same frame with a cross-fade from `from` at `progress`.
    public func crossFading(from: OverlayLayer, progress: Float) -> FrameContent {
        FrameContent(pixelBuffer: pixelBuffer, isMirrored: isMirrored, spotlight: spotlight, map: map, overlayStrength: overlayStrength,
                     crossFade: OverlayCrossFade(from: from, progress: progress))
    }

    public init(
        pixelBuffer: CVPixelBuffer, isMirrored: Bool = false, spotlight: SpotlightOverlay? = nil, map: MapOverlay? = nil,
        overlayStrength: Float = Self.defaultOverlayStrength, crossFade: OverlayCrossFade? = nil
    ) {
        self.pixelBuffer = pixelBuffer
        self.isMirrored = isMirrored
        self.spotlight = spotlight
        self.map = map
        self.crossFade = crossFade
        self.overlayStrength = overlayStrength
    }
}

/// Draws frames: the live `MTKView` renderer on screen, the offscreen renderer for snapshots (ADR-031).
@MainActor
public protocol FrameRendering: AnyObject {
    func render(_ content: FrameContent)
}
