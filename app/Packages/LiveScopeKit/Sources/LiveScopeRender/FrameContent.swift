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

    public static let defaultOverlayStrength: Float = 0.6

    public init(
        pixelBuffer: CVPixelBuffer, isMirrored: Bool = false, spotlight: SpotlightOverlay? = nil, map: MapOverlay? = nil,
        overlayStrength: Float = Self.defaultOverlayStrength
    ) {
        self.pixelBuffer = pixelBuffer
        self.isMirrored = isMirrored
        self.spotlight = spotlight
        self.map = map
        self.overlayStrength = overlayStrength
    }
}

/// Draws frames: the live `MTKView` renderer on screen, the offscreen renderer for snapshots (ADR-031).
@MainActor
public protocol FrameRendering: AnyObject {
    func render(_ content: FrameContent)
}
