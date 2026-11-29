# 05 App runtime

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Module names refer to [02-architecture.md](02-architecture.md) section 4; model inputs and outputs to [04-model-contract.md](04-model-contract.md).

## 1. Camera pipeline (iOS)

- Device: back wide-angle camera (`.builtInWideAngleCamera`, position `.back`).
- Format: search `device.formats` for the first format with 1280x720 dimensions whose frame-rate ranges include 30 fps, and assign it to `activeFormat` inside `lockForConfiguration()`; frame duration locked to 1/30 s. 720p is enough: the analysed square is 720x720 and is scaled down to 224x224 anyway, and smaller buffers cost less to scale and draw.
- Output: `AVCaptureVideoDataOutput`, pixel format `kCVPixelFormatType_32BGRA`, `alwaysDiscardsLateVideoFrames = true`, delegate on a dedicated serial queue `livescope.camera`.
- Orientation: the app is portrait-only on iPhone; set `videoRotationAngle = 90` on the output connection (iOS 17 API) so buffers arrive upright.
- Video stabilisation off (it adds latency and shifts the crop). Continuous autofocus and auto exposure.
- Session start/stop on a private serial queue, never on the main thread. Interruptions (`.wasInterrupted`, `.interruptionEnded`, runtime errors) map to the S1 `cameraUnavailable` state and back.

## 2. Preprocessing

1. Take the centred square of side `min(width, height)` from the BGRA buffer (no copy; a vImage buffer view with an offset).
2. Scale to 224x224 with `vImageScale_ARGB8888` and `kvImageHighQualityResampling` (Lanczos5). The default kernel left one fixture row at cosine 0.984 against PyTorch (edge differences up to 17/255 spread through attention); high quality passes every row (worst 0.991) for +0.008 ms (w1-app report, 2026-11-28) into a `CVPixelBuffer` from a `CVPixelBufferPool` of 3 IOSurface-backed BGRA buffers.
3. Wrap with `MLFeatureValue(pixelBuffer:)`. The model's input is an RGB image type; Core ML handles BGRA to RGB [verify in w1-app: the stub set's fixture frame goes through `Preprocessor` and the stub encoder, and the `residual` rows must match the PyTorch rows shipped with it at cosine >= 0.99, which fails on swapped channels and also checks crop and scale (04 section 5)].
4. Normalisation (ImageNet mean/std) happens inside the model, so the app never touches float pixels.

`PatchGrid` defines the geometry used by crop, display and hit testing: the analysed square in buffer coordinates, its n x n patch cells (n = 16 at 224, from the model's `livescope.input_size`), and the mapping from view coordinates to that square for the current layout (aspect-fit square inside the camera area). Crop and hit testing share this one type so they cannot drift apart.

## 3. Concurrency and frame dropping

```mermaid
sequenceDiagram
  participant Cam as CameraSource (camera queue)
  participant Eng as FeatureEngine (actor)
  participant Cau as CausalEngine (actor)
  participant VM as LiveViewModel (MainActor)
  participant R as FrameRenderer (main, MTKView)
  Cam->>Eng: FrameTicket via AsyncStream(.bufferingNewest(1))
  Eng->>Eng: preprocess, encoder (ANE), top-k (CPU), read feature columns, stabilise
  Eng->>VM: EngineOutput via AsyncStream(.bufferingNewest(1))
  VM->>R: draw(frame, overlay)
  VM-->>Cau: every output while S5 is live; once for a frozen frame
  Cau->>VM: CausalReadout
```

- One inference in flight. The camera stream buffers only the newest frame, so while the model runs, older frames are dropped (latest wins). The camera's own late-frame discarding covers the delegate queue.
- `FeatureEngine` is an actor owning the `LiveScopeEncoder` (`.cpuAndNeuralEngine`) and `LiveScopeTopK` (`.cpuOnly`) models, the preprocessor pools, the `FeatureStabilizer` and `LatencyStats`. Per frame it runs the encoder, passes the encoder's `z` `MLMultiArray` straight into the top-k model (never copied whole), then builds a `FeatureFrame` (Swift arrays, `Sendable`): indices with group offsets added, values, `featureMax`, the `FeatureColumn`s requested for this frame (Spotlight feature, 5 rail features, and in S5 the ablated feature and its control; 04 section 2.3), and the `residual` only while S5 is open. Both calls use the async `prediction(from:)` API.
- The `z` array of the latest frame stays alive until the next output replaces it. When the person freezes the frame, the engine keeps that frame's `z` (4 MB) so the inspector and S5 can read any feature's exact column on demand.
- Model loading: the bundle ships compiled `.mlmodelc`; the app target passes their URLs into the engines. The first load on a device compiles for the ANE (10-15 s on the M4 Pro in spike A; [verify] on device and whether later launches hit the cache). S1 `loadingModel` covers this with named steps, and loading starts at app launch, before the person presses Start.
- `EngineOutput` carries the camera `CVPixelBuffer` that was analysed (for display), the `FeatureFrame`, the stabilised state and per-stage timings. At most 2 camera buffers are retained by the app (one in flight, one displayed), well under the capture pool size.
- `LiveViewModel` (`@Observable`, `@MainActor`) keeps only the latest output. SwiftUI-visible properties update at most 10 Hz (rail) and 2 Hz (HUD); the renderer is fed every output.
- `CausalEngine` is a separate actor owning the tail model. In S5 `live` it receives every output (tail at batch 3 took 1.7 ms on the M4 Pro ANE) and skips a frame if still busy; in S5 `frozen` it runs once on the frozen frame.
- Freeze (S2) cancels nothing: the VM stops forwarding new outputs to the screen, keeps the frozen output, and the engine pauses consuming frames (camera keeps running so resume is instant).
- Thermal: `ThermalMonitor` observes `ProcessInfo.thermalStateDidChangeNotification`. `.serious`: the engine processes every second frame (15 fps target) and S1 shows `thermalReduced`. `.critical`: inference pauses (`thermalPaused`). Back to `.fair` or `.nominal`: full rate.
- Background: on scene phase `.background` the session stops; on return it restarts and the engine resets the stabiliser.

## 4. Rendering

`FrameRenderer` draws the analysed camera frame and the overlay in one `MTKView` pass, so the overlay always matches the pixels it describes (an `AVCaptureVideoPreviewLayer` would show a newer frame than the overlay, which visibly misaligns when the phone moves). The cost is display latency equal to the inference time, which is acceptable at <= 25 ms (ADR-015). The only exception is the last step of the latency fallback ladder (section 9).

- Camera texture: `CVMetalTextureCacheCreateTextureFromImage` on the BGRA buffer, no copy.
- The full camera frame is drawn aspect-fill into the camera area, with the region outside the analysed square multiplied by 0.75 (dimmed).
- Spotlight overlay: a 16x16 `r16Float` texture built from the feature's exact `FeatureColumn` (smoothed per patch, section 5.4) divided by the feature's `scale` and clamped to [0, 1]. The overlay saturates at `scale` on purpose, while the rail score (section 5.1) keeps headroom up to 1.5; the two clamps differ deliberately. Sampled with bilinear filtering, mapped through a perceptual colour map (256-entry lookup texture), alpha = `overlayStrength * smoothstep(0.1, 0.4, v)` so weak noise stays invisible.
- Map overlay (visual v2, ADR-050): a dot-matrix field, one dot at the centre of each of the 16x16 patches, coloured by the dominant rail feature (desaturated 5-hue palette) with radius and opacity growing with its strength; patches below the threshold keep only a small neutral grid dot, and pixels between dots stay exactly the photo, so the image remains readable. Inputs are the same two textures as before (slot index and strength from the rail features' columns). ~~Solid per-patch fills with darker edges~~ replaced 2026-11-29: they hid the photo and read as a debug view.
- Spotlight (visual v2): the focused feature gets a soft glow over its active patches, cold patches dimmed to 0.55, a hairline amber contour at the 0.3 level, and a callout (label + SF Mono value) pinned to its peak patch with a leader line. Hairline corner brackets frame the analysed square. Live and offscreen renderers share these shaders.
- Inspector outline: the tapped patch cell is drawn as a 2 px white rounded rectangle with a dark 1 px halo (legible on any image), in SwiftUI over the frame view rather than in the shader, so it appears identically in snapshots (w2-app, 2026-11-29).
- The S2 inspector is an in-layout bottom panel that starts just below the analysed square, not a system sheet, so the whole square stays visible and tappable while frozen; system sheets block taps on macOS and are not rasterised by `ImageRenderer` (w2-app, 2026-11-29).
- The view redraws only when a new output arrives or the overlay settings change (`isPaused = true`, `enableSetNeedsDisplay = true`).
- Sample photo mode uses the same path with a texture loaded from the photo.
- Snapshot and screenshot path (ADR-031): `FrameRendering` is a protocol with two implementations, the `MTKView`-backed live renderer and an offscreen renderer that runs the same shaders into a texture and returns a `CGImage`. In snapshot builds the screen hosts an `Image` of that `CGImage` instead of the `MTKView` wrapper, so `ImageRenderer` captures the frame, overlay and chrome together. Shader output is unit-tested on fixture textures. A debug launch argument `-livescopeState <state>` (with a fixture frame) opens any state directly, so `xcrun simctl io booted screenshot` can capture fully composed screens for the owner's review sheet.

## 5. Stabilisation: EMA and hysteresis

All parameters are time-based so behaviour does not change when the frame rate drops. With frame interval `dt` seconds and time constant `tau`, `alpha = 1 - exp(-dt / tau)` (`alpha = 1` when `tau = 0`).

### 5.1 Per-frame feature score
For each feature `f` eligible at the current level (not dense; labelled unless "Show unlabelled" is on). With an interim catalog (`interim: true`) every non-dead, non-dense feature is eligible, "Show unlabelled" is forced on, features show as "Feature #id" and the HUD shows "interim catalog", so the rail and Map work from 12/6 (04 section 4):

`s_f = (1 / 256) * sum over patches p of min(v_pf / scale_f, 1.5)`

where `v_pf` is the value in any top-k slot of patch `p` with index `f` (0 if absent) and `scale_f` is the feature's 99th-percentile activation from the catalog. Normalising by `scale_f` stops a few always-strong features from dominating. Scores come from slots (ranking only); R1 measures how much activation mass the slots miss (03 section 6).

Scores are kept for every group at every level; only eligibility follows the level, so a level change finds the new group's scores already warm and the reserved slots re-fill at once (w2-app, 2026-11-29).

### 5.2 Feature EMA
`e_f <- e_f + alpha_r * (s_f - e_f)` for every tracked feature (features absent this frame get `s_f = 0` and decay). A feature is tracked when it appears; it is dropped when `e_f < 1e-4`.

### 5.3 Rail: level-aware slots and hysteresis (5 slots)
- Slot classes (ADR-026): at Coarse all 5 slots are open to G0. At Mid, 3 slots are reserved for G1 features and 2 are open to G0 and G1. At Fine, 3 slots are reserved for G2 features and 2 are open to all. Reserved slots are filled from their group by score; open slots by score from the remaining eligible features. A level change therefore always brings new features into view, while the inspector stays cumulative.
- Enter: a non-member `c` replaces the weakest member `w` of the same slot class only if `e_c > 1.3 * e_w` continuously for `T_enter`, and `w` has been in the rail for at least `T_dwell`.
- Exit: a member leaves when `e_w < e_min` continuously for `T_exit`; its slot is then refilled by the strongest eligible non-member of that slot class with `e >= e_min`.
- Slots keep their position and colour while their feature stays; a replacement takes over the slot. A level change re-fills reserved slots immediately (no `T_enter` wait), since the person asked for it.

### 5.4 Per-patch overlay EMA
For the Spotlight feature and the 5 rail features, from their exact columns: `h_pf <- h_pf + alpha_h * (v_pf - h_pf)` (6 x 256 floats).

### 5.5 Parameters
One tuned preset ships; debug builds can switch stabilisation Off (ADR-034, replacing three user presets).

| Setting | `tau` rail | `tau` patch | `T_enter` | `T_exit` | `T_dwell` | `e_min` |
|-|-|-|-|-|-|-|
| Tuned (default; starting values) | 250 ms | 100 ms | 300 ms | 500 ms | 1.0 s | 0.01 |
| Off (debug only) | 0 | 0 | 0 | 0 | 0 | 0.005 |

With Off, the enter ratio is 1.0 instead of 1.3, so Off equals raw ranking with reservation. Rail strength bars are drawn relative to the strongest rail member (floor 0.05) (w2-app, 2026-11-29).

Starting values are tuned in w3-app on device against SC7/SC8 (ADR-009). For that, debug builds show two HUD counters instead of exporting logs: the mean raw top-5 Jaccard between consecutive frames over the last 30 s (SC7) and the number of rail changes in the last 5 s (SC8).

## 6. Tap hit testing

1. Convert the tap point from view coordinates to the analysed square using `PatchGrid` (accounts for the aspect-fit layout and, on Mac, horizontal mirroring of the front camera).
2. Outside the square: ignore the tap (no freeze).
3. Inside: `col = floor(x * 16)`, `row = floor(y * 16)`, clamped to 0..15; patch index `p = row * 16 + col` (row-major, top-left origin, the same order as the model's patch tokens; see contract).
4. The inspector lists the slots of patch `p` with value > 0, filtered by level, sorted by `v / scale` descending.
5. While frozen, taps move the selection without unfreezing.

## 7. Matryoshka level filter

Level `m` in {512, 2048, 8192}. The contract reserves fixed slot ranges per group (26 for G0, 15 for G1, 7 for G2 in contract 2, read from the model's `livescope.slots` metadata), so eligibility filtering keeps slot ranges 0-25 for Coarse, 0-40 for Mid and 0-47 for Fine without re-ranking; display (inspector rows, rail) still sorts the union by `v / scale`. Because the encoder is shared, a G0 feature's activation is identical at every level, which is what makes "zoom" honest rather than three separate models.

## 8. Causal view runtime

Mechanism and rationale are in [06-causal-demo.md](06-causal-demo.md). Steps per readout:
1. Take the frame's `residual` [261, 384] and the exact columns of the chosen feature `f` and of the control.
2. Build three residuals: original; ablated (for every patch `p`, `x_p <- x_p - z_pf * d_f`, using the full column, so patches where `f` is active but outside its group's slots are ablated too); control (same with the control). Done on CPU with `vDSP` (at most 256 axpy operations of length 384 each per row).
3. Run the tail model once with input `residual` [3, 261, 384], get `logits` [3, 1000].
4. Softmax each row; publish `CausalReadout`.

Control selection, re-picked at most every 2 s in live mode so its row does not flicker (ADR-025):
- Matched feature `g`: active in the frame, not dense, not `f`, with total mass (`featureSum`) within 0.5x-2x of `f`'s and active-patch count (`featureCount`) within 0.5x-2x of `f`'s; the nearest on mass wins. Candidates are filtered on these two 8,192-value outputs (a vDSP pass, < 0.1 ms) and only the winner's column is read (ADR-038).
- Fallback when none qualifies: a random direction `r_f` (unit vector from a seed fixed per feature `f`, scaled to length `1 / c` like every decoder row) applied with `f`'s own per-patch coefficients, `x_p <- x_p - z_pf * r_f`. The row is labelled "Without a random direction". The row is never empty.

Display:
- `frozen`: computed once; numbers fixed.
- `live`: the displayed class rows stay pinned to the original's top 3 for at least 1 s before re-ranking; displayed probabilities are smoothed with `tau = 250 ms`.

## 9. Performance budget (iPhone 16 Pro)

The ceilings below stay inside the SC2 gate of 20 fps (50 ms per frame) in both live view and S5; the targets give 30 fps and more.

| Stage | Where | Ceiling | Target | Notes |
|-|-|-|-|-|
| Crop + scale to 224 | CPU (vImage) | 3 ms | 1.5 ms | per frame |
| Encoder | ANE (`.cpuAndNeuralEngine`) | - | 10 ms | 4.3 ms p50 on M4 Pro (spike A) |
| `z` handoff + top-k | CPU (`.cpuOnly`) | 4 ms | 3 ms | 1.2 ms on M4 Pro (spike A) |
| Encoder + top-k together | | 25 ms p50 (SC1 gate) | 12 ms | 5.5 ms p50 / 6.0 ms p95 on M4 Pro; device needs manual check |
| Column reads + decode + stabiliser | CPU | 2 ms | 1 ms | 256x32 slots, <= 8 columns |
| Render frame + overlay | GPU | 4 ms | 2 ms | one pass |
| SwiftUI updates | main | 4 ms each | 2 ms, at <= 10 Hz | rail diffing |
| Live view total | | 38 ms (26 fps) | 18.5 ms (54 fps) | sum of the rows above |
| Control-candidate filter on `featureSum` / `featureCount` | CPU | 0.2 ms | 0.1 ms | vDSP over 2 x 8,192 values, at most every 2 s in live mode |
| Causal edit | CPU | 1 ms | 0.5 ms | vDSP |
| Tail model, batch 3 | ANE | 7 ms | 5 ms [verify on device] | 1.7 ms on M4 Pro for 2 blocks (L = 10, spike A); about 0.8 ms more (L = 9) or less (L = 11) per block at batch 3 |
| S5 live total | | 46.2 ms (22 fps) | 24.1 ms (41 fps) | live total + filter + edit + tail; the demo's most important screen |
| Camera to display latency | end to end | 80 ms | 60 ms | measured with frame timestamps |

The HUD shows fps (displayed outputs per second over the last 2 s), model p50/p95 (encoder + top-k) over the last 120 frames, and thermal state, as one tiny SF Mono line in the image's bottom-right corner; it is off by default in Release, and the SC7/SC8 counters appear as a second line only when the debug setting is on (ADR-050). `LatencyStats` keeps a ring buffer and computes percentiles by sorting a copy (120 values, negligible).

Fallback ladder (from [10-risks.md](10-risks.md) RISK-1 and RISK-2), applied in order and re-measured after each step:
1. Loop at 15-20 fps with encoder + top-k within its gate (the loop is bound elsewhere): rail SwiftUI refresh 10 -> 5 Hz and HUD 2 -> 1 Hz; per-patch EMA only for rail and Spotlight features (already the default).
2. Encoder + top-k p50 > 25 ms: encoder on `.all` (never the top-k model).
3. Still over: input 196x196 (14x14 = 196 patches, about 25% fewer tokens), which may be taken directly (ADR-039), or read layer 9 (one block fewer, ~0.3 ms on the M4 Pro, so it only helps near the gate). If the 12/2 stub check fails SC1, the 196 stub is checked on the device the same day, and R1 trains layers 9, 10 and 11, at 196 if that is the input chosen.
4. Top-k step alone > 4 ms: Swift top-k (04 section 2.2).
5. Loop still below 15 fps: process every second frame. Only in this step the display shows every camera frame with the last overlay (an explicit exception to ADR-015; the overlay then lags by one analysed frame and can visibly trail fast motion).

Spike A measured 308x308 input at 11.3 ms on the M4 Pro; a 308 option is only considered after the device check, and only if 224 leaves > 2x headroom.

## 10. macOS webcam target

- Purpose: let judges without the iPhone build try LiveScope on any Apple-silicon Mac with a webcam, give the owner a no-phone smoke check every week, and serve as the quick UI-iteration target (ADR-027).
- Scope: the phone layout (the same SwiftUI screens and sheets) inside a fixed-aspect window, minimum 430x900 pt, resizable proportionally. Settings opens as the same S6 sheet, not a separate Settings scene. Built in w1-app alongside iOS and kept building every week.
- Differences, all in the app target or small `#if os(macOS)` points: `CameraSource` device discovery (built-in, external and Continuity Camera via `AVCaptureDevice.DiscoverySession`, first available camera; a picker is not built); front-facing webcams are shown mirrored and `PatchGrid` mirrors hit testing accordingly, while the model always sees the unmirrored image; sample photos as on iOS.
- Sandbox with the camera entitlement; no network entitlement.
- Already out of scope ([09-schedule.md](09-schedule.md) section 4, ADR-027): a bespoke sidebar layout, drag-and-drop and "Open Image..." still input, a camera picker, a Settings scene.
- Distribution (ADR-022): unsigned zip on the GitHub Release (this Mac has only an Apple Development identity, no Developer ID certificate, so no notarisation). The README tells judges to right-click the app and choose Open, or run `xattr -dr com.apple.quarantine LiveScope.app`. A first-launch dry run on a second Mac account or machine is part of w2-app.
