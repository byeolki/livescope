import CoreGraphics
import LiveScopeCore
import Metal
import MetalKit

/// Draws each new output into an `MTKView` once (05 section 4): the view is paused and redraws on demand, so the
/// overlay always matches the analysed pixels on screen.
@MainActor
public final class LiveFrameRenderer: NSObject, FrameRendering, MTKViewDelegate {
    private let pass: FrameRenderPass
    private var content: FrameContent?
    public let view: MTKView

    public init(colorMap: ColorMap, mapPalette: [SIMD3<Float>]) throws {
        pass = try FrameRenderPass(colorMap: colorMap, mapPalette: mapPalette)
        view = MTKView(frame: .zero, device: pass.device)
        super.init()
        view.colorPixelFormat = FrameRenderPass.pixelFormat
        view.framebufferOnly = true
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = self
    }

    public func render(_ content: FrameContent) {
        self.content = content
        #if os(iOS)
        view.setNeedsDisplay()
        #else
        view.needsDisplay = true
        #endif
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        render(content: content)
    }

    public func draw(in view: MTKView) {
        render(content: content)
    }

    private func render(content: FrameContent?) {
        guard let content, let drawable = view.currentDrawable, let commandBuffer = pass.queue.makeCommandBuffer() else { return }
        let size = view.drawableSize
        let square = PatchGrid.aspectFitSquare(in: CGRect(origin: .zero, size: size))
        do {
            try pass.encode(content, into: drawable.texture, squareInView: square, commandBuffer: commandBuffer)
            commandBuffer.present(drawable)
            commandBuffer.commit()
        } catch {
            commandBuffer.commit()
        }
    }
}
