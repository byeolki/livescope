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
    /// Per-layer texture caches: index 0 for the current overlay, 1 for the one fading out.
    private var strengthTextures: [(any MTLTexture)?] = [nil, nil]
    private var slotTextures: [(any MTLTexture)?] = [nil, nil]
    private let emptyOverlay: any MTLTexture
    private let emptySlots: any MTLTexture
    private let mapPalette: [SIMD4<Float>]
    private var recentCameraTextures: [CVMetalTexture] = []
    private static let retainedCameraTextureCount = 3

    /// - Parameter mapPalette: the Map hue of each rail slot, sRGB 0...1.
    init(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(), colorMap: ColorMap, mapPalette: [SIMD3<Float>]) throws {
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
        let emptySlotsDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Uint, width: 1, height: 1, mipmapped: false)
        emptySlots = device.makeTexture(descriptor: emptySlotsDescriptor)!
        emptySlots.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [MapOverlay.noSlot], bytesPerRow: 1)
        self.mapPalette = mapPalette.map { SIMD4($0, 1) }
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
            overlayMode: 0, mapSide: 1, previousMode: 0, previousMapSide: 1,
            crossFade: content.crossFade?.progress ?? 1)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setFragmentTexture(camera, index: 0)
        (uniforms.overlayMode, uniforms.mapSide) = bind(content.overlay, encoder: encoder, valuesIndex: 1, slotsIndex: 3, cache: 0)
        (uniforms.previousMode, uniforms.previousMapSide) = bind(
            content.crossFade?.from ?? .none, encoder: encoder, valuesIndex: 4, slotsIndex: 5, cache: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setFragmentTexture(colorMapTexture, index: 2)
        var palette = mapPalette.isEmpty ? [SIMD4<Float>(repeating: 0)] : mapPalette
        encoder.setFragmentBytes(&palette, length: MemoryLayout<SIMD4<Float>>.stride * palette.count, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        // CoreVideo textures must outlive the GPU read; a few frames of history covers every in-flight draw.
        recentCameraTextures.append(cvTexture)
        if recentCameraTextures.count > Self.retainedCameraTextureCount { recentCameraTextures.removeFirst() }
    }

    /// Binds an overlay's textures and returns its shader mode and Map side.
    private func bind(_ layer: OverlayLayer, encoder: any MTLRenderCommandEncoder, valuesIndex: Int, slotsIndex: Int, cache: Int) -> (UInt32, UInt32) {
        switch layer {
        case .none:
            encoder.setFragmentTexture(emptyOverlay, index: valuesIndex)
            encoder.setFragmentTexture(emptySlots, index: slotsIndex)
            return (0, 1)
        case .spotlight(let spotlight):
            encoder.setFragmentTexture(strengthTexture(spotlight.values, side: spotlight.side, cache: cache), index: valuesIndex)
            encoder.setFragmentTexture(emptySlots, index: slotsIndex)
            return (1, 1)
        case .map(let map):
            encoder.setFragmentTexture(strengthTexture(map.strengths, side: map.side, cache: cache), index: valuesIndex)
            encoder.setFragmentTexture(slotTexture(map, cache: cache), index: slotsIndex)
            return (2, UInt32(map.side))
        }
    }

    /// Per-patch strength (Spotlight value or Map strength) as an `r16Float` side x side texture.
    private func strengthTexture(_ values: [Float], side: Int, cache: Int) -> any MTLTexture {
        if strengthTextures[cache]?.width != side {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: side, height: side, mipmapped: false)
            descriptor.usage = .shaderRead
            strengthTextures[cache] = device.makeTexture(descriptor: descriptor)
        }
        let texture = strengthTextures[cache]!
        let halves = values.map(Float16.init)
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: halves, bytesPerRow: side * 2)
        return texture
    }

    /// Map slot indices as an `r8Uint` side x side texture, read with nearest lookup.
    private func slotTexture(_ map: MapOverlay, cache: Int) -> any MTLTexture {
        if slotTextures[cache]?.width != map.side {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Uint, width: map.side, height: map.side, mipmapped: false)
            descriptor.usage = .shaderRead
            slotTextures[cache] = device.makeTexture(descriptor: descriptor)
        }
        let texture = slotTextures[cache]!
        texture.replace(region: MTLRegionMake2D(0, 0, map.side, map.side), mipmapLevel: 0, withBytes: map.slots, bytesPerRow: map.side)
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
    var overlayMode: UInt32
    var mapSide: UInt32
    var previousMode: UInt32
    var previousMapSide: UInt32
    var crossFade: Float
}
