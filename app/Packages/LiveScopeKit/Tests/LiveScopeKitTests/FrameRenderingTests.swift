import CoreGraphics
import CoreVideo
import Foundation
import LiveScopeCore
import LiveScopeRender
import Testing
import simd

@MainActor
struct FrameRenderingTests {
    let colorMap = ColorMap(anchors: [SIMD3(0.1, 0.0, 0.3), SIMD3(0.9, 0.3, 0.1), SIMD3(1.0, 0.95, 0.6)])

    func gray(width: Int, height: Int) -> CVPixelBuffer {
        PixelBuffers.make(width: width, height: height) { _, _ in (100, 100, 100) }
    }

    /// A spotlight with feature value `scale` in `hotPatch` and 0 elsewhere.
    func spotlight(hotPatch: Int) -> SpotlightOverlay {
        var values = [Float](repeating: 0, count: 256)
        values[hotPatch] = 3.0
        return SpotlightOverlay(column: FeatureColumn(feature: 1, values: values), scale: 3.0, side: 16)
    }

    func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> SIMD3<Float> {
        let data = image.dataProvider!.data! as Data
        let offset = y * image.bytesPerRow + x * 4
        return SIMD3(Float(data[offset + 2]), Float(data[offset + 1]), Float(data[offset]))
    }

    func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, tolerance: Float = 2) -> Bool {
        let difference = simd_abs(a - b)
        return difference.max() <= tolerance
    }

    /// The Spotlight composite: the colour map screened over the photo at `glow`, after dimming by `dim`.
    func spotlit(_ base: Float, heat: SIMD3<Float>, glow: Float, dim: Float = 1) -> SIMD3<Float> {
        let c = SIMD3<Float>(repeating: base * dim / 255)
        return (SIMD3<Float>(repeating: 1) - (SIMD3<Float>(repeating: 1) - c) * (SIMD3<Float>(repeating: 1) - heat * glow)) * 255
    }

    @Test func `spotlight glows on its patch and dims cold patches by 0.75 x strength`() throws {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 1280, height: 720), spotlight: spotlight(hotPatch: 0), overlayStrength: 0.6))
        let expected = spotlit(100, heat: colorMap.color(at: 1), glow: 0.6 * 1.0)
        #expect(close(pixel(image, 4, 4), expected), "hot \(pixel(image, 4, 4)) vs \(expected)")
        let dimmed = SIMD3<Float>(repeating: 100 * (1 - 0.75 * 0.6))
        #expect(close(pixel(image, 85, 85), dimmed), "cold \(pixel(image, 85, 85))")
        #expect(close(pixel(image, 155, 5), dimmed))
    }

    @Test func `a hairline contour traces where the spotlight crosses 0.3`() throws {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap)
        // Patch (8, 8) centred at pixel 85; bilinear values fall from 1 there to 0 at pixel 95, crossing 0.3 near 92.
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 1280, height: 720), spotlight: spotlight(hotPatch: 8 * 16 + 8)))
        let contour = colorMap.color(at: 0.85) * 255
        #expect(simd_abs(pixel(image, 91, 85) - contour).max() < 40, "on the contour \(pixel(image, 91, 85)) vs \(contour)")
        #expect(simd_abs(pixel(image, 87, 85) - contour).max() > 60, "inside, off the contour \(pixel(image, 87, 85))")
    }

    @Test func `mirrored display moves the top-left patch to the top-right`() throws {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 1280, height: 720), isMirrored: true, spotlight: spotlight(hotPatch: 0)))
        #expect(pixel(image, 155, 5).x > 120, "glow at the top-right \(pixel(image, 155, 5))")
        #expect(close(pixel(image, 5, 5), SIMD3(repeating: 100 * (1 - 0.75 * 0.6))))
    }

    @Test func `outside the analysed square the frame is dimmed to 0.75`() throws {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 320), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 720, height: 1280)))
        #expect(close(pixel(image, 80, 40), SIMD3(repeating: 75)))
        #expect(close(pixel(image, 80, 160), SIMD3(repeating: 100)))
        #expect(close(pixel(image, 80, 5), SIMD3(repeating: 0)), "above the camera frame stays black")
    }

    @Test func `weak activations get no glow, only the dimming`() throws {
        let values = [Float](repeating: 0.25, count: 256)
        let weak = SpotlightOverlay(column: FeatureColumn(feature: 1, values: values), scale: 3.0, side: 16)
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 1280, height: 720), spotlight: weak))
        let centre = pixel(image, 85, 85)
        #expect(centre.x == centre.z && centre.x < 60, "neutral and dimmed \(centre)")
    }

    @Test func `colour map lightness rises monotonically`() {
        let lightness = stride(from: Float(0), through: 1, by: 0.05).map { value -> Float in
            let c = colorMap.color(at: value)
            return 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
        }
        #expect(zip(lightness, lightness.dropFirst()).allSatisfy { $0 <= $1 + 0.01 })
    }
}

@MainActor
struct MapRenderingTests {
    let palette: [SIMD3<Float>] = [SIMD3(1, 0, 0), SIMD3(0, 0, 1), SIMD3(0, 1, 0), SIMD3(1, 1, 0), SIMD3(1, 0, 1)]
    let colorMap = ColorMap(anchors: [SIMD3(0, 0, 0), SIMD3(1, 1, 1)])

    func render(_ map: MapOverlay) throws -> CGImage {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap, mapPalette: palette)
        let frame = PixelBuffers.make(width: 1280, height: 720) { _, _ in (100, 100, 100) }
        return try renderer.makeImage(FrameContent(pixelBuffer: frame, map: map, overlayStrength: 0.6))
    }

    func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> SIMD3<Float> {
        let data = image.dataProvider!.data! as Data
        let offset = y * image.bytesPerRow + x * 4
        return SIMD3(Float(data[offset + 2]), Float(data[offset + 1]), Float(data[offset]))
    }

    /// Left half of a 2x2 grid is slot 0 (red), right-top slot 1 (blue), right-bottom empty; 80 px cells.
    var map: MapOverlay {
        MapOverlay(side: 2, slots: [0, 1, 0, MapOverlay.noSlot], strengths: [1, 1, 1, 0])
    }

    /// A full-strength dot's centre: the hue at 0.78 over the darkening halo (strength 0.6).
    func dotCentre(_ hue: SIMD3<Float>) -> SIMD3<Float> {
        let alpha: Float = 0.6 * 1.3
        let haloed = SIMD3<Float>(repeating: 100 * (1 - 0.45 * alpha * 0.75))
        return haloed + alpha * (hue - haloed)
    }

    @Test func `each patch draws one dot at its centre in its slot hue, and the photo between dots stays clear`() throws {
        let image = try render(map)
        #expect(simd_abs(pixel(image, 40, 40) - dotCentre(SIMD3(255, 0, 0))).max() <= 2, "\(pixel(image, 40, 40))")
        #expect(simd_abs(pixel(image, 120, 40) - dotCentre(SIMD3(0, 0, 255))).max() <= 2, "\(pixel(image, 120, 40))")
        #expect(simd_abs(pixel(image, 4, 4) - SIMD3(repeating: 100)).max() <= 2, "between dots")
        #expect(simd_abs(pixel(image, 79, 40) - SIMD3(repeating: 100)).max() <= 2, "between dots")
    }

    @Test func `an empty patch keeps only a faint grid dot`() throws {
        let image = try render(map)
        let centre = pixel(image, 120, 120)
        #expect(centre.x > 130 && centre.x < 170 && centre.x == centre.z, "grid dot \(centre)")
        #expect(simd_abs(pixel(image, 130, 130) - SIMD3(repeating: 100)).max() <= 2)
    }

    @Test func `a dot's radius grows with its strength, and faint patches keep the grid dot`() throws {
        let image = try render(MapOverlay(side: 2, slots: [0, 0, 0, MapOverlay.noSlot], strengths: [1, 0.2, 0.1, 0]))
        // 18 px right of each centre: inside the strong dot (22 px), outside the weak one and its halo (15 px).
        #expect(pixel(image, 58, 40).x > 190, "strong \(pixel(image, 58, 40))")
        #expect(simd_abs(pixel(image, 138, 40) - SIMD3(repeating: 100)).max() <= 2, "weak \(pixel(image, 138, 40))")
        #expect(pixel(image, 120, 40).x > 150 && pixel(image, 120, 40).y < 100, "weak still coloured at its centre")
        let faint = pixel(image, 40, 120)
        #expect(faint.x == faint.z && faint.x > 130, "below the threshold only the neutral grid dot \(faint)")
    }
}
