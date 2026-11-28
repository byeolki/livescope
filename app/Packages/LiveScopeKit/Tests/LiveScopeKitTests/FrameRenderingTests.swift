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

    @Test func `spotlight colours its patch with the colour map and leaves cold patches clear`() throws {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 1280, height: 720), spotlight: spotlight(hotPatch: 0), overlayStrength: 0.6))
        let hot = colorMap.color(at: 1) * 255
        let expected = SIMD3<Float>(repeating: 100) + 0.6 * (hot - SIMD3(repeating: 100))
        #expect(close(pixel(image, 4, 4), expected), "hot \(pixel(image, 4, 4)) vs \(expected)")
        #expect(close(pixel(image, 85, 85), SIMD3(repeating: 100)))
        #expect(close(pixel(image, 155, 5), SIMD3(repeating: 100)))
    }

    @Test func `mirrored display moves the top-left patch to the top-right`() throws {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 1280, height: 720), isMirrored: true, spotlight: spotlight(hotPatch: 0)))
        #expect(!close(pixel(image, 155, 5), SIMD3(repeating: 100), tolerance: 10))
        #expect(close(pixel(image, 5, 5), SIMD3(repeating: 100)))
    }

    @Test func `outside the analysed square the frame is dimmed to 0.75`() throws {
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 320), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 720, height: 1280)))
        #expect(close(pixel(image, 80, 40), SIMD3(repeating: 75)))
        #expect(close(pixel(image, 80, 160), SIMD3(repeating: 100)))
        #expect(close(pixel(image, 80, 5), SIMD3(repeating: 0)), "above the camera frame stays black")
    }

    @Test func `weak activations stay invisible`() throws {
        var values = [Float](repeating: 0.25, count: 256)
        values[0] = 0.25
        let weak = SpotlightOverlay(column: FeatureColumn(feature: 1, values: values), scale: 3.0, side: 16)
        let renderer = try OffscreenFrameRenderer(pixelSize: CGSize(width: 160, height: 160), colorMap: colorMap)
        let image = try renderer.makeImage(FrameContent(pixelBuffer: gray(width: 1280, height: 720), spotlight: weak))
        #expect(close(pixel(image, 85, 85), SIMD3(repeating: 100)))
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

    /// Left half of a 2x2 grid is slot 0 (red), right-top slot 1 (blue), right-bottom empty.
    var map: MapOverlay {
        MapOverlay(side: 2, slots: [0, 1, 0, MapOverlay.noSlot], strengths: [1, 1, 1, 0])
    }

    @Test func `patches are tinted with their slot hue and empty patches stay clear`() throws {
        let image = try render(map)
        let gray = SIMD3<Float>(repeating: 100)
        let red = gray + 0.6 * (SIMD3(255, 0, 0) - gray)
        let blue = gray + 0.6 * (SIMD3(0, 0, 255) - gray)
        #expect(simd_abs(pixel(image, 20, 20) - red).max() <= 2)
        #expect(simd_abs(pixel(image, 140, 20) - blue).max() <= 2)
        #expect(simd_abs(pixel(image, 140, 140) - gray).max() <= 2)
    }

    @Test func `a darker edge separates patches with different slots`() throws {
        let image = try render(map)
        // x = 79 is the last pixel column of the left cell; its right neighbour belongs to another slot.
        let edge = pixel(image, 79, 20)
        let inside = pixel(image, 60, 20)
        #expect(edge.x < inside.x * 0.75, "edge \(edge) vs inside \(inside)")
        #expect(simd_abs(pixel(image, 20, 79) - pixel(image, 20, 60)).max() <= 2, "same slot below: no edge")
    }
}
