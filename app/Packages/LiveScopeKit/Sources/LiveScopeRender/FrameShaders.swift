/// Metal source, compiled at runtime so the same shaders work from `swift test`, Xcode and both apps
/// without a SwiftPM metallib build step.
enum FrameShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct FrameUniforms {
        float2 viewSize;        // drawable pixels
        float2 frameSize;       // camera buffer pixels
        float4 squareInView;    // x, y, side, unused: analysed square in drawable pixels
        float4 squareInFrame;   // x, y, side, unused: analysed square in buffer pixels
        float outsideDim;
        float overlayStrength;
        uint mirrored;
        uint hasOverlay;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 pixel;
    };

    vertex VertexOut frameVertex(uint id [[vertex_id]], constant FrameUniforms &u [[buffer(0)]]) {
        float2 corners[4] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(1, 1) };
        float2 c = corners[id];
        VertexOut out;
        out.position = float4(c.x * 2 - 1, 1 - c.y * 2, 0, 1);
        out.pixel = c * u.viewSize;
        return out;
    }

    fragment float4 frameFragment(VertexOut in [[stage_in]],
                                  constant FrameUniforms &u [[buffer(0)]],
                                  texture2d<float> camera [[texture(0)]],
                                  texture2d<float> overlay [[texture(1)]],
                                  texture2d<float> colorMap [[texture(2)]]) {
        constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);
        float2 p = in.pixel;
        if (u.mirrored != 0) { p.x = u.viewSize.x - p.x; }
        float scale = u.squareInFrame.z / u.squareInView.z;
        float2 framePixel = (p - u.squareInView.xy) * scale + u.squareInFrame.xy;
        if (any(framePixel < 0) || any(framePixel >= u.frameSize)) { return float4(0, 0, 0, 1); }
        float3 color = camera.sample(linearClamp, framePixel / u.frameSize).rgb;
        float2 squareUV = (p - u.squareInView.xy) / u.squareInView.z;
        bool inside = all(squareUV >= 0) && all(squareUV < 1);
        if (!inside) { return float4(color * u.outsideDim, 1); }
        if (u.hasOverlay != 0) {
            float v = overlay.sample(linearClamp, squareUV).r;
            float alpha = u.overlayStrength * smoothstep(0.1, 0.4, v);
            float3 heat = colorMap.sample(linearClamp, float2(v, 0.5)).rgb;
            color = mix(color, heat, alpha);
        }
        return float4(color, 1);
    }
    """
}
