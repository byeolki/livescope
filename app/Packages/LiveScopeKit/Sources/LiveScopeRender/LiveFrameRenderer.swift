import CoreGraphics
import LiveScopeCore
import Metal
import MetalKit
import QuartzCore

/// Draws each new output into an `MTKView` once (05 section 4): the view is paused and redraws on demand, so the
/// overlay always matches the analysed pixels on screen.
@MainActor
public final class LiveFrameRenderer: NSObject, FrameRendering, MTKViewDelegate {
    private let pass: FrameRenderPass
    private var content: FrameContent?
    public let view: MTKView
    /// The overlay last shown, the start of the next cross-fade.
    private var shownOverlay: OverlayLayer = .none
    private var fade: (from: OverlayLayer, start: Double, duration: Double)?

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
        guard fade == nil else { return }
        shownOverlay = content.overlay
        requestDraw()
    }

    /// Draws `content`, cross-fading from the overlay on screen over `duration` seconds (01 F4: 200 ms on a level
    /// or mode change, 150 ms under Reduce Motion). Frames that arrive during the fade keep fading toward theirs.
    public func render(_ content: FrameContent, crossFadeDuration duration: Double) {
        let from = currentlyVisibleOverlay()
        self.content = content
        guard duration > 0, from != content.overlay else {
            fade = nil
            shownOverlay = content.overlay
            requestDraw()
            return
        }
        fade = (from, Self.now, duration)
        view.isPaused = false
    }

    private static var now: Double { CACurrentMediaTime() }

    /// Mid-fade, the outgoing overlay is still the one the eye is on.
    private func currentlyVisibleOverlay() -> OverlayLayer {
        guard let fade else { return shownOverlay }
        return (Self.now - fade.start) / fade.duration < 0.5 ? fade.from : (content?.overlay ?? .none)
    }

    private func requestDraw() {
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
        guard let content, let fade else {
            render(content: content)
            return
        }
        let linear = (Self.now - fade.start) / fade.duration
        if linear >= 1 {
            self.fade = nil
            shownOverlay = content.overlay
            view.isPaused = true
            render(content: content)
        } else {
            render(content: content.crossFading(from: fade.from, progress: Float(CubicBezier.strongEaseOut.value(at: linear))))
        }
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
