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
    // Dot field (Map): radius in cell units from the weakest to the strongest patch, and the empty-cell grid dot.
    // Patches under kDotThreshold of their feature's scale keep the grid dot, so faint background firing stays quiet.
    constant float kDotMinRadius = 0.08;
    constant float kDotMaxRadius = 0.28;
    constant float kGridDotRadius = 0.045;
    constant float kGridDotAlpha = 0.32;
    constant float kDotHalo = 0.07;
    constant float kDotHaloAlpha = 0.45;
    constant float kDotThreshold = 0.15;
    // Spotlight: the rest of the image dims, the active region glows, and a hairline contour traces it.
    constant float kSpotlightDim = 0.75;
    constant float kGlow = 1.0;
    constant float kContourLevel = 0.3;
    constant float kContourColor = 0.85;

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

    /// Coverage of a disc of `radius` pixels at `distance` pixels from its centre, anti-aliased over one pixel.
    float disc(float distance, float radius) {
        return clamp(radius - distance + 0.5, 0.0, 1.0);
    }

    /// Map (mode 2): one dot per patch at the cell centre, radius and opacity scaled by the strength of its rail
    /// feature, in that slot's hue, over a dark halo; empty patches keep a faint grid dot. The photo between the
    /// dots is untouched.
    float3 applyDotField(float3 color, uint mapSide, float2 squareUV, float squareSide, float strength,
                         texture2d<float> values, texture2d<uint> slots, constant float4 *palette) {
        float side = float(mapSide);
        float cellPixels = squareSide / side;
        float2 cellPosition = squareUV * side;
        uint2 cell = uint2(clamp(floor(cellPosition), 0.0, side - 1.0));
        float distance = length(fract(cellPosition) - 0.5) * cellPixels;
        uint slot = slots.read(cell).r;
        float v = values.read(cell).r;
        if (slot == kNoSlot || v < kDotThreshold) {
            float radius = max(kGridDotRadius * cellPixels, 0.75);
            return mix(color, float3(1.0), kGridDotAlpha * strength / 0.6 * disc(distance, radius));
        }
        float radius = mix(kDotMinRadius, kDotMaxRadius, v) * cellPixels;
        float alpha = min(1.0, strength * 1.3) * mix(0.55, 1.0, v);
        color = mix(color, color * 0.25, kDotHaloAlpha * alpha * disc(distance, radius + kDotHalo * cellPixels));
        return mix(color, palette[slot].rgb, alpha * disc(distance, radius));
    }

    /// Spotlight (mode 1): the exact column, bilinear between patch centres. Outside the active region the image
    /// dims; inside, the colour map glows (screen blend, so the photo stays readable); a one-pixel contour marks
    /// where the value crosses `kContourLevel`.
    float3 applySpotlight(float3 color, float2 squareUV, float squareSide, float strength,
                          texture2d<float> values, texture2d<float> colorMap) {
        constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);
        float v = values.sample(linearClamp, squareUV).r;
        color *= mix(1.0 - kSpotlightDim * strength, 1.0, smoothstep(0.05, 0.3, v));
        float3 heat = colorMap.sample(linearClamp, float2(v, 0.5)).rgb;
        float glow = strength * kGlow * smoothstep(0.1, 0.7, v);
        color = 1.0 - (1.0 - color) * (1.0 - heat * glow);
        // Gradient over one drawable pixel, taken by hand so the line is the same width in every renderer.
        float step = 1.0 / squareSide;
        float right = values.sample(linearClamp, squareUV + float2(step, 0)).r;
        float below = values.sample(linearClamp, squareUV + float2(0, step)).r;
        float gradient = max(abs(right - v) + abs(below - v), 1e-4);
        float line = 1.0 - smoothstep(0.5, 1.25, abs(v - kContourLevel) / gradient);
        float3 contour = colorMap.sample(linearClamp, float2(kContourColor, 0.5)).rgb;
        return mix(color, contour, 0.9 * line);
    }

    /// Blends one overlay (Spotlight or Map) over `color` at `squareUV`.
    float3 applyOverlay(float3 color, uint mode, uint mapSide, float2 squareUV, float squareSide, float strength,
                        texture2d<float> values, texture2d<uint> slots, texture2d<float> colorMap, constant float4 *palette) {
        if (mode == 1) { return applySpotlight(color, squareUV, squareSide, strength, values, colorMap); }
        if (mode == 2) { return applyDotField(color, mapSide, squareUV, squareSide, strength, values, slots, palette); }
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
