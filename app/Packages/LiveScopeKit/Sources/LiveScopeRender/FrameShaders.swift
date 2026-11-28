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
        uint overlayMode;       // 0 none, 1 Spotlight, 2 Map
        uint mapSide;           // patch grid side for the Map index texture
        uint previousMode;      // overlay being faded out, same codes
        uint previousMapSide;
        float crossFade;        // 0 shows the previous overlay, 1 the current one
    };

    constant uint kNoSlot = 255;
    constant float kMapEdgeDarkening = 0.6;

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

    /// Blends one overlay (Spotlight or Map) over `color` at `squareUV`.
    float3 applyOverlay(float3 color, uint mode, uint mapSide, float2 squareUV, float squareSide, float strength,
                        texture2d<float> values, texture2d<uint> slots, texture2d<float> colorMap, constant float4 *palette) {
        constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);
        if (mode == 1) {
            float v = values.sample(linearClamp, squareUV).r;
            float alpha = strength * smoothstep(0.1, 0.4, v);
            float3 heat = colorMap.sample(linearClamp, float2(v, 0.5)).rgb;
            return mix(color, heat, alpha);
        }
        if (mode == 2) {
            float side = float(mapSide);
            uint2 cell = uint2(clamp(floor(squareUV * side), 0.0, side - 1.0));
            uint slot = slots.read(cell).r;
            if (slot != kNoSlot) {
                float v = values.sample(linearClamp, squareUV).r;
                float alpha = strength * smoothstep(0.1, 0.4, v);
                color = mix(color, palette[slot].rgb, alpha);
            }
            // One drawable pixel to the right and below: a different slot there marks a region edge.
            float step = 1.0 / squareSide;
            uint2 right = uint2(clamp(floor((squareUV + float2(step, 0)) * side), 0.0, side - 1.0));
            uint2 below = uint2(clamp(floor((squareUV + float2(0, step)) * side), 0.0, side - 1.0));
            bool isEdge = (slots.read(right).r != slot) || (slots.read(below).r != slot);
            if (isEdge) { color *= kMapEdgeDarkening; }
        }
        return color;
    }

    fragment float4 frameFragment(VertexOut in [[stage_in]],
                                  constant FrameUniforms &u [[buffer(0)]],
                                  texture2d<float> camera [[texture(0)]],
                                  texture2d<float> overlay [[texture(1)]],
                                  texture2d<float> colorMap [[texture(2)]],
                                  texture2d<uint> mapSlots [[texture(3)]],
                                  texture2d<float> previousOverlay [[texture(4)]],
                                  texture2d<uint> previousSlots [[texture(5)]],
                                  constant float4 *mapPalette [[buffer(1)]]) {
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
        float3 current = applyOverlay(color, u.overlayMode, u.mapSide, squareUV, u.squareInView.z, u.overlayStrength,
                                      overlay, mapSlots, colorMap, mapPalette);
        if (u.crossFade >= 1.0) { return float4(current, 1); }
        float3 previous = applyOverlay(color, u.previousMode, u.previousMapSide, squareUV, u.squareInView.z, u.overlayStrength,
                                       previousOverlay, previousSlots, colorMap, mapPalette);
        return float4(mix(previous, current, u.crossFade), 1);
    }
    """
}
