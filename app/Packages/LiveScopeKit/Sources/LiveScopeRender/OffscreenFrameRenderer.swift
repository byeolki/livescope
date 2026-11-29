import CoreGraphics
import Foundation
import LiveScopeCore
import Metal

/// Runs the live shaders into an offscreen texture and returns a `CGImage`, so snapshots and screenshots
/// capture the frame and overlay that `ImageRenderer` cannot rasterise from an `MTKView` (ADR-031).
@MainActor
public final class OffscreenFrameRenderer: FrameRendering {
    private let pass: FrameRenderPass
    public let pixelSize: CGSize
    public private(set) var image: CGImage?

    public init(pixelSize: CGSize, colorMap: ColorMap, mapPalette: [SIMD3<Float>] = []) throws {
        pass = try FrameRenderPass(colorMap: colorMap, mapPalette: mapPalette)
        self.pixelSize = pixelSize
    }

    public func render(_ content: FrameContent) {
        image = try? makeImage(content)
    }

    /// Draws `content` with the analysed square aspect-fit in `pixelSize`, as in the live layout.
    public func makeImage(_ content: FrameContent) throws -> CGImage {
        let width = Int(pixelSize.width), height = Int(pixelSize.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: FrameRenderPass.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = pass.device.makeTexture(descriptor: descriptor), let commandBuffer = pass.queue.makeCommandBuffer() else {
            throw FrameRenderPass.Failure.noDevice
        }
        let square = PatchGrid.aspectFitSquare(in: CGRect(origin: .zero, size: pixelSize))
        try pass.encode(content, into: target, squareInView: square, commandBuffer: commandBuffer)
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

