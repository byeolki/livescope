import CoreGraphics

/// Geometry shared by the crop, the display and hit testing, so the three cannot drift apart (05 section 2).
///
/// Patch index `p = row * side + col`, row 0 at the top of the upright image, col 0 at its left, in the
/// unmirrored image the model sees (04 section 2.2).
public struct PatchGrid: Equatable, Sendable {
    /// DINOv2's patch side in model pixels.
    public static let patchSize = 14

    /// Model input side S (`livescope.input_size`).
    public let inputSize: Int

    /// - Precondition: `inputSize` is a positive multiple of `patchSize`; `ModelMetadata` validates this at the boundary.
    public init(inputSize: Int) {
        precondition(inputSize > 0 && inputSize % Self.patchSize == 0, "input size \(inputSize) is not a multiple of 14")
        self.inputSize = inputSize
    }

    /// Patch grid side n = S / 14 (16 at 224, 14 at 196).
    public var side: Int { inputSize / Self.patchSize }
    public var patchCount: Int { side * side }

    /// The centred square of side `min(width, height)` in buffer pixels that the model analyses.
    public static func analysedSquare(width: Int, height: Int) -> CGRect {
        let side = min(width, height)
        return CGRect(x: (width - side) / 2, y: (height - side) / 2, width: side, height: side)
    }

    /// The largest square centred in `area`; where the analysed square is drawn in the layout.
    public static func aspectFitSquare(in area: CGRect) -> CGRect {
        let side = min(area.width, area.height)
        return CGRect(x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side)
    }

    /// Maps a view point to the patch under it.
    /// - Parameters:
    ///   - point: tap location in view coordinates.
    ///   - square: where the analysed square is drawn, in the same coordinates.
    ///   - isMirrored: true when the display is mirrored (Mac front webcam) while the model sees the unmirrored image.
    /// - Returns: the patch index, or nil when the point lies outside the square.
    public func patchIndex(at point: CGPoint, in square: CGRect, isMirrored: Bool = false) -> Int? {
        guard square.width > 0, square.height > 0,
              point.x >= square.minX, point.x < square.maxX,
              point.y >= square.minY, point.y < square.maxY
        else { return nil }
        var u = (point.x - square.minX) / square.width
        let v = (point.y - square.minY) / square.height
        if isMirrored { u = 1 - u }
        let col = min(max(Int((u * CGFloat(side)).rounded(.down)), 0), side - 1)
        let row = min(max(Int((v * CGFloat(side)).rounded(.down)), 0), side - 1)
        return row * side + col
    }

    /// The rectangle of a patch cell inside `square`, honouring display mirroring.
    public func cellRect(ofPatch patch: Int, in square: CGRect, isMirrored: Bool = false) -> CGRect {
        let row = patch / side
        var col = patch % side
        if isMirrored { col = side - 1 - col }
        let cell = square.width / CGFloat(side)
        return CGRect(x: square.minX + CGFloat(col) * cell, y: square.minY + CGFloat(row) * square.height / CGFloat(side),
                      width: cell, height: square.height / CGFloat(side))
    }
}
