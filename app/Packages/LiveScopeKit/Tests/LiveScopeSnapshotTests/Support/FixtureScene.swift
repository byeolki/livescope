import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import LiveScopeCore
import LiveScopeRender
import LiveScopeUI

/// The committed stub fixtures (app/Fixtures): the frame, its recorded analysis and the stub catalog.
@MainActor
struct FixtureScene {
    let frame: CVPixelBuffer
    let analysis: RecordedAnalysis
    let featureFrame: FeatureFrame
    let catalog: FeatureCatalog
    let thumbs: Data

    init() throws {
        let directory = Snapshot.fixturesDirectory
        frame = try Self.pixelBuffer(from: directory.appending(path: "frame.jpg"))
        analysis = try JSONDecoder().decode(RecordedAnalysis.self, from: Data(contentsOf: directory.appending(path: "frame-analysis.json")))
        featureFrame = try analysis.featureFrame()
        catalog = try FeatureCatalog.decode(from: Data(contentsOf: directory.appending(path: "FeatureCatalog/catalog.json")))
        thumbs = try Data(contentsOf: directory.appending(path: "FeatureCatalog/thumbs.bin"))
    }

    var spotlight: SpotlightOverlay {
        let feature = analysis.spotlightFeature
        return SpotlightOverlay(column: analysis.column(feature)!, scale: Float(catalog.features[feature].scale), side: analysis.grid.side)
    }

    /// The camera area drawn by the offscreen renderer, as the live `MTKView` would show it.
    func cameraImage(size: CGSize, spotlight: SpotlightOverlay?) throws -> CGImage {
        let renderer = try OffscreenFrameRenderer(
            pixelSize: CGSize(width: size.width * Snapshot.scale, height: size.height * Snapshot.scale), colorMap: Tokens.spotlightColorMap)
        return try renderer.makeImage(FrameContent(pixelBuffer: frame, spotlight: spotlight))
    }

    func thumbnail(_ slice: FeatureCatalog.Thumbnail) -> CGImage? {
        let data = thumbs.subdata(in: slice.offset..<(slice.offset + slice.length))
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func pixelBuffer(from url: URL) throws -> CVPixelBuffer {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any]() as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary
        CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, attributes, &buffer)
        let result = buffer!
        CVPixelBufferLockBaseAddress(result, [])
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(result), width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(result), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        CVPixelBufferUnlockBaseAddress(result, [])
        return result
    }
}
