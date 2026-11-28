import CoreGraphics
import CoreVideo
import LiveScopeCore
import Metal

/// The single draw shared by the live and offscreen renderers: camera frame aspect-filled around the analysed
/// square, the outside dimmed, the Spotlight heatmap blended inside (05 section 4).
@MainActor
final class FrameRenderPass {
    static let outsideDim: Float = 0.75
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    enum Failure: Error {
        case noDevice
        case textureCache(CVReturn)
        case cameraTexture(CVReturn)
    }

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private let textureCache: CVMetalTextureCache
    private let colorMapTexture: any MTLTexture
    private var overlayTexture: (any MTLTexture)?
    private let emptyOverlay: any MTLTexture
    private var recentCameraTextures: [CVMetalTexture] = []
    private static let retainedCameraTextureCount = 3

    init(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(), colorMap: ColorMap) throws {
        guard let device, let queue = device.makeCommandQueue() else { throw Failure.noDevice }
        self.device = device
        self.queue = queue

        let library = try device.makeLibrary(source: FrameShaders.source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "frameVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "frameFragment")
        descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard status == kCVReturnSuccess, let cache else { throw Failure.textureCache(status) }
        textureCache = cache

        let lut = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: ColorMap.entryCount, height: 1, mipmapped: false)
        lut.usage = .shaderRead
        colorMapTexture = device.makeTexture(descriptor: lut)!
        let bytes = colorMap.rgba8()
        colorMapTexture.replace(region: MTLRegionMake2D(0, 0, ColorMap.entryCount, 1), mipmapLevel: 0, withBytes: bytes, bytesPerRow: ColorMap.entryCount * 4)

        let empty = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: 1, height: 1, mipmapped: false)
        emptyOverlay = device.makeTexture(descriptor: empty)!
    }

    /// Encodes the frame draw into `target`, which must be `pixelFormat` and the drawable's pixel size.
    /// - Parameter squareInView: where the analysed square sits in target pixels.
    func encode(_ content: FrameContent, into target: any MTLTexture, squareInView: CGRect, commandBuffer: any MTLCommandBuffer) throws {
        let width = CVPixelBufferGetWidth(content.pixelBuffer), height = CVPixelBufferGetHeight(content.pixelBuffer)
        var cvTexture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, content.pixelBuffer, nil, .bgra8Unorm, width, height, 0, &cvTexture)
        guard status == kCVReturnSuccess, let cvTexture, let camera = CVMetalTextureGetTexture(cvTexture) else {
            throw Failure.cameraTexture(status)
        }

        let squareInFrame = PatchGrid.analysedSquare(width: width, height: height)
        var uniforms = FrameUniforms(
            viewSize: SIMD2(Float(target.width), Float(target.height)),
            frameSize: SIMD2(Float(width), Float(height)),
            squareInView: SIMD4(Float(squareInView.minX), Float(squareInView.minY), Float(squareInView.width), 0),
            squareInFrame: SIMD4(Float(squareInFrame.minX), Float(squareInFrame.minY), Float(squareInFrame.width), 0),
            outsideDim: Self.outsideDim,
            overlayStrength: content.overlayStrength,
            mirrored: content.isMirrored ? 1 : 0,
            hasOverlay: content.spotlight == nil ? 0 : 1)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setFragmentTexture(camera, index: 0)
        encoder.setFragmentTexture(content.spotlight.map(overlay(for:)) ?? emptyOverlay, index: 1)
        encoder.setFragmentTexture(colorMapTexture, index: 2)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        // CoreVideo textures must outlive the GPU read; a few frames of history covers every in-flight draw.
        recentCameraTextures.append(cvTexture)
        if recentCameraTextures.count > Self.retainedCameraTextureCount { recentCameraTextures.removeFirst() }
    }

    private func overlay(for spotlight: SpotlightOverlay) -> any MTLTexture {
        if overlayTexture?.width != spotlight.side {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: spotlight.side, height: spotlight.side, mipmapped: false)
            descriptor.usage = .shaderRead
            overlayTexture = device.makeTexture(descriptor: descriptor)
        }
        let texture = overlayTexture!
        let halves = spotlight.values.map(Float16.init)
        texture.replace(region: MTLRegionMake2D(0, 0, spotlight.side, spotlight.side), mipmapLevel: 0, withBytes: halves, bytesPerRow: spotlight.side * 2)
        return texture
    }
}

/// Mirrors `FrameUniforms` in the shader; field order and padding must match.
struct FrameUniforms {
    var viewSize: SIMD2<Float>
    var frameSize: SIMD2<Float>
    var squareInView: SIMD4<Float>
    var squareInFrame: SIMD4<Float>
    var outsideDim: Float
    var overlayStrength: Float
    var mirrored: UInt32
    var hasOverlay: UInt32
}
