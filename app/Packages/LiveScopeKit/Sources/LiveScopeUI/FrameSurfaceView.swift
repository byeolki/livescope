import LiveScopeRender
import MetalKit
import SwiftUI

/// Hosts the live `MTKView`, or an `Image` of an offscreen render in snapshots (ADR-031).
struct FrameSurfaceView: View {
    let surface: FrameSurface

    var body: some View {
        switch surface {
        case .none:
            Color.clear
        case .still(let image):
            Image(decorative: image, scale: 1).resizable()
        case .live(let renderer):
            MetalViewHost(view: renderer.view)
        case .rendered(let render):
            GeometryReader { proxy in
                if let image = render(proxy.size) {
                    Image(decorative: image, scale: 1).resizable()
                }
            }
        }
    }
}

#if os(iOS)
struct MetalViewHost: UIViewRepresentable {
    let view: MTKView
    func makeUIView(context: Context) -> MTKView { view }
    func updateUIView(_ uiView: MTKView, context: Context) {}
}
#else
struct MetalViewHost: NSViewRepresentable {
    let view: MTKView
    func makeNSView(context: Context) -> MTKView { view }
    func updateNSView(_ nsView: MTKView, context: Context) {}
}
#endif
