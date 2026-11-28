# 05 App runtime

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Module names refer to [02-architecture.md](02-architecture.md) section 4; model inputs and outputs to [04-model-contract.md](04-model-contract.md).

## 1. Camera pipeline (iOS)

- Device: back wide-angle camera (`.builtInWideAngleCamera`, position `.back`).
- Format: the first `activeFormat` with 1280x720 dimensions that supports 30 fps; frame duration locked to 1/30 s. 720p is enough: the analysed square is 720x720 and is scaled down to 224x224 anyway, and smaller buffers cost less to scale and draw.
- Output: `AVCaptureVideoDataOutput`, pixel format `kCVPixelFormatType_32BGRA`, `alwaysDiscardsLateVideoFrames = true`, delegate on a dedicated serial queue `livescope.camera`.
- Orientation: the app is portrait-only on iPhone; set `videoRotationAngle = 90` on the output connection (iOS 17 API) so buffers arrive upright.
- Video stabilisation off (it adds latency and shifts the crop). Continuous autofocus and auto exposure.
- Session start/stop on a private serial queue, never on the main thread. Interruptions (`.wasInterrupted`, `.interruptionEnded`, runtime errors) map to the S1 `cameraUnavailable` state and back.

## 2. Preprocessing

1. Take the centred square of side `min(width, height)` from the BGRA buffer (no copy; a vImage buffer view with an offset).
2. Scale to 224x224 with `vImageScale_ARGB8888` (high-quality resampling flag off; measured cost is part of the w1-app report) into a `CVPixelBuffer` from a `CVPixelBufferPool` of 3 IOSurface-backed BGRA buffers.
3. Wrap with `MLFeatureValue(pixelBuffer:)`. The model's input is an RGB image type; Core ML handles BGRA to RGB [verify in w1-app: unit test feeds a known BGRA buffer to the stub model and checks channel order via a colour-probe output].
4. Normalisation (ImageNet mean/std) happens inside the model, so the app never touches float pixels.

`PatchGrid` defines the geometry used by crop, display and hit testing: the analysed square in buffer coordinates, its 16x16 patch cells, and the mapping from view coordinates to that square for the current layout (aspect-fit square inside the camera area). Crop and hit testing share this one type so they cannot drift apart.

## 3. Concurrency and frame dropping

```mermaid
sequenceDiagram
  participant Cam as CameraSource (camera queue)
  participant Eng as FeatureEngine (actor)
  participant Cau as CausalEngine (actor)
  participant VM as LiveViewModel (MainActor)
  participant R as FrameRenderer (main, MTKView)
  Cam->>Eng: FrameTicket via AsyncStream(.bufferingNewest(1))
  Eng->>Eng: preprocess, encoder (ANE), top-k (CPU), decode, stabilise
  Eng->>VM: EngineOutput via AsyncStream(.bufferingNewest(1))
  VM->>R: draw(frame, overlay)
  VM-->>Cau: every output while S5 is visible
  Cau->>VM: CausalReadout
```

- One inference in flight. The camera stream buffers only the newest frame, so while the model runs, older frames are dropped (latest wins). The camera's own late-frame discarding covers the delegate queue.
- `FeatureEngine` is an actor owning the `LiveScopeEncoder` (`.cpuAndNeuralEngine`) and `LiveScopeTopK` (`.cpuOnly`) models, the preprocessor pools, the `FeatureStabilizer` and `LatencyStats`. Per frame it runs the encoder, passes the encoder's `z` `MLMultiArray` straight into the top-k model (never copied into Swift arrays), then copies the small outputs (indices with group offsets added, values, `featureMax`, optionally `residual`) into a `FeatureFrame` (Swift arrays, `Sendable`) before the next prediction can reuse buffers. Both calls use the async `prediction(from:)` API.
- Model loading: the bundle ships compiled `.mlmodelc`; the first load on a device compiles for the ANE (10-15 s on the M4 Pro in spike A; [verify] on device and whether later launches hit the cache). S1 `loadingModel` covers this with named steps, and loading starts at app launch, before the person presses Start.
- `EngineOutput` carries the camera `CVPixelBuffer` that was analysed (for display), the `FeatureFrame`, the residual for causal mode (only when causal mode is on, to avoid copying 200 KB per frame otherwise), the stabilised state and per-stage timings. At most 2 camera buffers are retained by the app (one in flight, one displayed), well under the capture pool size.
- `LiveViewModel` (`@Observable`, `@MainActor`) keeps only the latest output. SwiftUI-visible properties (rail, HUD) update at most 10 Hz (rail) and 2 Hz (HUD); the renderer is fed every output.
- `CausalEngine` is a separate actor owning the tail model; it receives every output while S5 is visible (tail at batch 3 took 1.7 ms on the M4 Pro ANE) and skips a frame if still busy.
- Freeze (S2) cancels nothing: the VM stops forwarding new outputs to the screen, keeps the frozen output, and the engine pauses consuming frames (camera keeps running so resume is instant).
- Thermal: `ThermalMonitor` observes `ProcessInfo.thermalStateDidChangeNotification`. `.serious`: the engine processes every second frame (15 fps target) and S1 shows `thermalReduced`. `.critical`: inference pauses (`thermalPaused`). Back to `.fair` or `.nominal`: full rate.
- Background: on scene phase `.background` the session stops; on return it restarts and the engine resets the stabiliser.

## 4. Rendering

`FrameRenderer` draws the analysed camera frame and the overlay in one `MTKView` pass, so the overlay always matches the pixels it describes (an `AVCaptureVideoPreviewLayer` would show a newer frame than the overlay, which visibly misaligns when the phone moves). The cost is display latency equal to the inference time, which is acceptable at <= 25 ms.

- Camera texture: `CVMetalTextureCacheCreateTextureFromImage` on the BGRA buffer, no copy.
- The full camera frame is drawn aspect-fill into the camera area, with the region outside the analysed square multiplied by 0.75 (dimmed).
- Spotlight overlay: a 16x16 `r16Float` texture of smoothed per-patch values divided by the feature's `scale` (catalog), clamped to [0, 1]. Sampled with bilinear filtering, mapped through a perceptual colour map (magma-like, 256-entry lookup texture), alpha = `overlayStrength * smoothstep(0.1, 0.4, v)` so weak noise stays invisible.
- Map overlay: a 16x16 `r8Uint` texture with the rail slot index (0-4, 255 = none) of the dominant rail feature per patch and a second `r16Float` texture with its strength. The shader uses nearest sampling for the index, bilinear for the strength, and a 1 px darker edge between patches with different indices, so regions read as shapes.
- Inspector outline: the tapped patch cell is drawn as a 2 px white rounded rectangle with a dark 1 px halo (legible on any image).
- The view redraws only when a new output arrives or the overlay settings change (`isPaused = true`, `enableSetNeedsDisplay = true`).
- Sample photo mode uses the same path with a texture loaded from the photo.

## 5. Stabilisation: EMA and hysteresis

All parameters are time-based so behaviour does not change when the frame rate drops. With frame interval `dt` seconds and time constant `tau`, `alpha = 1 - exp(-dt / tau)` (`alpha = 1` when `tau = 0`).

### 5.1 Per-frame feature score
For each feature `f` eligible at the current level (not dense; labelled unless "Show unlabelled" is on):

`s_f = (1 / 256) * sum over patches p of min(v_pf / scale_f, 1.5)`

where `v_pf` is the value in any top-k slot of patch `p` with index `f` (0 if absent) and `scale_f` is the feature's 99th-percentile activation from the catalog. Normalising by `scale_f` stops a few always-strong features from dominating.

### 5.2 Feature EMA
`e_f <- e_f + alpha_r * (s_f - e_f)` for every tracked feature (features absent this frame get `s_f = 0` and decay). A feature is tracked when it appears; it is dropped when `e_f < 1e-4`.

### 5.3 Rail hysteresis (5 slots)
- Enter: a non-member `c` replaces the weakest member `w` only if `e_c > 1.3 * e_w` continuously for `T_enter`, and `w` has been in the rail for at least `T_dwell`.
- Exit: a member leaves when `e_w < e_min` continuously for `T_exit`; its slot is then refilled by the strongest non-member with `e >= e_min`.
- Slots keep their position and colour while their feature stays; a replacement takes over the slot.

### 5.4 Per-patch overlay EMA
For the spotlight feature and the 5 rail features: `h_pf <- h_pf + alpha_h * (v_pf - h_pf)` (6 x 256 floats).

### 5.5 Presets
| Preset | `tau` rail | `tau` patch | `T_enter` | `T_exit` | `T_dwell` | `e_min` |
|-|-|-|-|-|-|-|
| Off | 0 | 0 | 0 | 0 | 0 | 0.005 |
| Normal (default) | 250 ms | 100 ms | 300 ms | 500 ms | 1.0 s | 0.01 |
| Strong | 600 ms | 250 ms | 600 ms | 1.0 s | 2.0 s | 0.01 |

These values are tentative (ADR-009) and tuned in w3-app on device against SC7/SC8. The stabiliser also logs, for the debug HUD and the stability check, the raw top-5 set by `s_f` per frame and the Jaccard index with the previous frame.

## 6. Tap hit testing

1. Convert the tap point from view coordinates to the analysed square using `PatchGrid` (accounts for the aspect-fit layout and, on Mac, horizontal mirroring of the front camera).
2. Outside the square: ignore the tap (no freeze).
3. Inside: `col = floor(x * 16)`, `row = floor(y * 16)`, clamped to 0..15; patch index `p = row * 16 + col` (row-major, top-left origin, the same order as the model's patch tokens; see contract).
4. The inspector lists the slots of patch `p` with value > 0, filtered by level, sorted by `v / scale` descending.
5. While frozen, taps move the selection without unfreezing.

## 7. Matryoshka level filter

Level `m` in {512, 2048, 8192}. The contract reserves fixed slot ranges per group (8 for group 0, 8 for group 1, 16 for group 2), so the level filter keeps slots 0-7 for Coarse, 0-15 for Mid and 0-31 for Fine, with no re-ranking needed; because the encoder is shared, a group-0 feature's activation is identical at every level, which is what makes "zoom" honest rather than three separate models.

## 8. Causal view runtime

Mechanism and rationale are in [06-causal-demo.md](06-causal-demo.md). Runtime steps per readout (every frame while S5 is visible):
1. Take the encoder's `residual` [261, 384] and the `FeatureFrame`.
2. Build three residuals: original; ablated (for every patch where feature `f` has a slot value `a > 0`, `x_p <- x_p - a * d_f`); control (same with the matched random feature `g`). Done on CPU with `vDSP` (at most 256 axpy operations of length 384 each).
3. Run the tail model once with input `residual` [3, 261, 384] (fixed batch of 3), get `logits` [3, 1000].
4. Softmax each row; publish `CausalReadout` (top-3 classes of the original with their probabilities in all three rows, plus each row's own top-1).

The control feature is re-picked at most every 2 s (so its row does not flicker) from features active in the frame, not dense, with total mass `sum_p a_pg` within 0.5x-2x of the chosen feature's mass, choosing the closest. If none qualifies, the row reads "No comparable feature in this frame".

## 9. Performance budget (iPhone 16 Pro, 30 fps)

| Stage | Where | Budget | Notes |
|-|-|-|-|
| Crop + scale to 224 | CPU (vImage) | <= 1.5 ms | per frame |
| Encoder | ANE (`.cpuAndNeuralEngine`) | target <= 10 ms | 4.3 ms p50 on M4 Pro (spike A) |
| `z` handoff + top-k | CPU (`.cpuOnly`) | target <= 3 ms | 1.2 ms on M4 Pro (spike A) |
| Encoder + top-k together | | <= 25 ms p50 (gate SC1), target <= 12 ms | 5.5 ms p50 / 6.0 ms p95 on M4 Pro (spike A); device needs manual check |
| Decode outputs + stabiliser | CPU | <= 1.0 ms | 256x32 slots |
| Render frame + overlay | GPU | <= 2 ms | one pass |
| SwiftUI updates | main | <= 2 ms each, at <= 10 Hz | rail diffing |
| Causal edit | CPU | <= 0.5 ms per frame | vDSP |
| Tail model, batch 3 | ANE (`.cpuAndNeuralEngine`) | <= 5 ms per frame [verify on device] | 1.7 ms on M4 Pro (spike A); only in S5 |
| Camera to display latency | end to end | <= 60 ms | measured with frame timestamps |

The HUD shows fps (displayed outputs per second over the last 2 s), model p50/p95 (encoder + top-k) over the last 120 frames, and thermal state. `LatencyStats` keeps a ring buffer and computes percentiles by sorting a copy (120 values, negligible).

Fallback triggers (from [10-risks.md](10-risks.md) R1, R2): if encoder + top-k p50 exceeds 25 ms on device, first run the encoder on `.all` (never the top-k model), then reduce the read layer to 9, then the input to 196x196 (14x14 patches); if the loop is below 15 fps after that, process every second frame and keep display at camera rate. If the top-k step alone exceeds 4 ms, replace it with Swift top-k (contract section 2.2). Spike A measured 308x308 input at 11.3 ms on the M4 Pro; a 308 option is only considered after the device check, and only if 224 leaves > 2x headroom.

## 10. macOS webcam target

- Purpose: let judges without the iPhone build try LiveScope on any Apple-silicon Mac with a webcam; also the development target for quick UI iteration.
- Same `LiveScopeKit`; differences only in the app target and a few `#if os(macOS)` points in `LiveScopeUI` (window layout, Settings scene) and `CameraSource` (device discovery: built-in, external and Continuity Camera via `AVCaptureDevice.DiscoverySession`; a camera picker in the menu).
- Front-facing webcams are shown mirrored; `PatchGrid` mirrors hit testing accordingly. The model always sees the unmirrored image.
- Window: minimum 960x640; image area left (square, fits height), sidebar right (320 pt) with rail (vertical list), inspector section and browser section. Causal view replaces the sidebar content with the readout panel.
- Extra input: drag an image file onto the window, or "Open Image..." (File menu), to analyse a still. Sample photos as on iOS.
- Sandbox with camera and user-selected read-only file entitlements; no network entitlement.
- Not in scope: menu bar mode, multiple windows, video files, iPad.
- Distribution to judges is decided by the owner (signing is on the escalate list); see Open questions in [09-schedule.md](09-schedule.md).
