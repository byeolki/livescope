import CoreGraphics
import CoreVideo
import Foundation
import LiveScopeCore
import LiveScopeRender
import simd
import Testing

struct CubicBezierTests {
    let curve = CubicBezier.strongEaseOut

    @Test func `the curve starts at 0, ends at 1 and rises monotonically`() {
        #expect(curve.value(at: 0) == 0)
        #expect(abs(curve.value(at: 1) - 1) < 1e-6)
        let samples = stride(from: 0.0, through: 1, by: 0.05).map(curve.value(at:))
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 })
    }

    @Test func `strong ease-out front-loads the change`() {
        #expect(curve.value(at: 0.25) > 0.6)
        #expect(curve.value(at: 0.5) > 0.85)
    }

    @Test func `a linear curve stays linear`() {
        let linear = CubicBezier(0.25, 0.25, 0.75, 0.75)
        for t in stride(from: 0.0, through: 1, by: 0.1) { #expect(abs(linear.value(at: t) - t) < 1e-5) }
    }
}

@MainActor
struct OverlayCrossFadeTests {
    let palette: [SIMD3<Float>] = [SIMD3(1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, 1, 0), SIMD3(1, 1, 0), SIMD3(1, 0, 1)]
    let red = MapOverlay(side: 2, slots: [0, 0, 0, 0], strengths: [1, 1, 1, 1])
    let blue = MapOverlay(side: 2, slots: [1, 1, 1, 1], strengths: [1, 1, 1, 1])

    func centre(progress: Float?) throws -> SIMD3<Float> {
        let renderer = try OffscreenFrameRenderer(
            pixelSize: CGSize(width: 160, height: 160), colorMap: ColorMap(anchors: [SIMD3(0, 0, 0), SIMD3(1, 1, 1)]), mapPalette: palette)
        let frame = PixelBuffers.make(width: 1280, height: 720) { _, _ in (100, 100, 100) }
        var content = FrameContent(pixelBuffer: frame, map: blue, overlayStrength: 0.6)
        if let progress { content = content.crossFading(from: .map(red), progress: progress) }
        let image = try renderer.makeImage(content)
        let data = image.dataProvider!.data! as Data
        let offset = 40 * image.bytesPerRow + 40 * 4
        return SIMD3(Float(data[offset + 2]), Float(data[offset + 1]), Float(data[offset]))
    }

    @Test func `progress 0 shows the old overlay, 1 the new one, and half blends them`() throws {
        // The dot at the centre of a full-strength cell: hue at 0.78 over the darkening halo.
        let alpha: Float = 0.6 * 1.3
        let haloed = SIMD3<Float>(repeating: 100 * (1 - 0.45 * alpha * 0.75))
        let oldColor = haloed + alpha * (SIMD3(255, 0, 0) - haloed)
        let newColor = haloed + alpha * (SIMD3(0, 0, 255) - haloed)
        #expect(simd_abs(try centre(progress: 0) - oldColor).max() <= 2)
        #expect(simd_abs(try centre(progress: 1) - newColor).max() <= 2)
        #expect(simd_abs(try centre(progress: nil) - newColor).max() <= 2)
        #expect(simd_abs(try centre(progress: 0.5) - (oldColor + newColor) / 2).max() <= 2)
    }
}
