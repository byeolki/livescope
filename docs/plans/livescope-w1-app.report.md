# LiveScope w1-app report

- Plan: [livescope-w1-app.md](livescope-w1-app.md)
- Branch: `work/app` (rebased on `origin/main` 020b5d5), local commits only, not pushed
- Date: 2026-11-28
- Status: **T1-T8 done; T9 scripts done.** Visual direction A approved by the owner on 2026-11-29 (ADR-043). Pending, all owner-side: device installs (12/2 stub, 12/5 real), the Mac webcam check, the signing xcconfig and the sample photos.

## Summary

| Task | Result |
|-|-|
| T1 scaffold | `app/project.yml` (xcodegen) with `LiveScope` (iOS 17) and `LiveScopeMac` (macOS 14, sandbox + camera entitlement, phone layout in a 430x900 min window). `Packages/LiveScopeKit` has four modules (Core, Engine, Render, UI) and two host-less test targets. Signing team comes from an untracked `Config/Signing.local.xcconfig` (example committed). |
| T2 core types | `PatchGrid` (n from `input_size`, mirrored hit testing), `SlotLayout`/`ModelMetadata` (layout from `livescope.groups`/`slots`), `FeatureFrame` (group offsets, slot interleave, level filter), `FeatureColumn` (strided, stride-aware), `LatencyStats` + `FrameRateCounter`, `ScreenState` (all 26 states of 01 section 7) with the staged `pendingStates` allowlist. |
| T3 artefacts | `scripts/fetch-artifacts.sh [--stub|--stub-196|<path>]` copies into gitignored `app/Artifacts/` and regenerates the project. [verify] resolved: xcodegen puts `.mlpackage` in the Sources phase and Xcode compiles it to `.mlmodelc` (no `coremlcompiler` step needed). `scripts/check-app-bundle.sh` passes for both apps. Contract validation (`ContractCheck`, `ModelContract`, `ModelSet`) refuses mismatched contract, role, sae id, geometry and catalog, with the 01 reason text. Tests find `app/Artifacts` through `#filePath` and skip with "run scripts/fetch-artifacts.sh --stub first". |
| T4 capture + preprocessing | `Preprocessor`: vImage centre-square scale into a 3-buffer IOSurface pool, refusing a 4th buffer. `CameraSource`: iOS back wide 720p30 BGRA, rotation 90, stabilisation off, interruptions mapped to statuses. Mac: first `DiscoverySession` camera, mirrored display. Fixture residual check passes (below), and a channel-swap control fails it as it should. |
| T5 engine + HUD | `FeatureEngine` actor: one inference in flight, newest frame wins, freeze, thermal gate. `ModelFrameAnalyser` passes the encoder's `z` `MLMultiArray` straight to top-k. Encoder `.cpuAndNeuralEngine`, top-k `.cpuOnly`. `ThermalPolicy`/`ThermalMonitor`. HUD line "30 fps · model 4.7 / 9.1 ms · nominal", throttled to 2 Hz. |
| T6 rendering | `FrameRendering` protocol: `LiveFrameRenderer` (paused `MTKView`, `CVMetalTextureCache`) and `OffscreenFrameRenderer` (same shaders, returns `CGImage`). Square drawn aspect-fit, outside × 0.75, Spotlight from the exact column ÷ `scale`, OKLab colour-map LUT, alpha = strength × smoothstep(0.1, 0.4, v). Shaders compile at runtime, so the same source works under `swift test`, Xcode and both apps. |
| T7 visual direction | Tokens in `LiveScopeUI/DesignTokens.swift`. Two directions were rendered (A "Instrument", B "Viewfinder"), each with S1 `live` and an S2 mock, at iPhone and Mac size, light and dark, as `ImageRenderer` stills. **The owner approved A on 2026-11-29 (ADR-043).** A's 8 stills, an A-only contact sheet and the rationale stay in [livescope-w1-app.shots/visual-direction/](livescope-w1-app.shots/visual-direction/README.md); B's stills were removed from the tree and are kept only in git history. Mock rail and inspector live in the snapshot test target only; no w2 screen was built. |
| T8 states + snapshots | `SamplePhotoSource`; S1 `loadingModel`, `live`, `cameraDenied`, `cameraUnavailable`, `modelError`, `sampleMode` with 01 copy; `LiveViewModel` (models load at launch with named steps, raw preview until ready, Spotlight = highest `featureMax`); 12 references in `app/Packages/LiveScopeKit/Tests/__Snapshots__/` (iOS, 402x874 @1x); SC10 coverage test passes with the staged allowlist; `-livescopeState <state>` opens any w1 state with fixture data. Contact sheets and a headless simulator screenshot are in [livescope-w1-app.shots/](livescope-w1-app.shots/). |
| T9 device/Mac support | `scripts/install-device.sh [--stub|--stub-196|<set>] [udid]` (needs the owner's team xcconfig; not run) and `scripts/build-mac.sh` (builds and prints the path, never launches; verified). Numbered owner script below. |

## Measured numbers (this Mac, M4 Pro; proxies, not device numbers)

- Fixture residual vs PyTorch rows (8 patches, stub encoder), cosine per row:
  - macOS: 0.99877 0.99946 0.99933 0.99873 0.99730 0.99644 0.99178 0.99890
  - iOS Simulator: worst 0.99103
  - With swapped channels: worst 0.734 (the check catches it)
- Mac latency, opt-in benchmark, 120 frames, release build:
  - encoder p50 3.43 ms / p95 8.13 ms
  - `z` handoff + top-k p50 1.06 / p95 1.67 ms
  - **encoder + top-k p50 4.66 / p95 9.10 ms** (spike A: 5.5)
  - preprocess p50 0.21 ms, decode p50 0.08 ms
- `outputBackings` on the top-k outputs: p50 0.63 → 0.55 ms. Too small to be worth the pooled-backing code, so the plain path stays; `z` is already handed over as the same `MLMultiArray`.
- vImage crop + scale 1280x720 → 224: default kernel p50 0.108 ms, high-quality (Lanczos5) p50 0.116 ms.

## Deviations from the plan or spec (each needs a conductor decision)

1. **High-quality resampling in `Preprocessor`** (05 section 2 says the flag is off).
   - With the default kernel, one fixture row reached only cosine 0.9841 (patch 219). The other seven rows were ≥ 0.9948.
   - Diagnosis:
     - The drop is the same on CPU, GPU and ANE, so it is not fp16 precision.
     - Feeding PIL's own 224 pixels gives ≥ 0.9994 on every row.
     - The vImage and PIL pixels differ by at most 1/255 at patch 219 itself but up to 17/255 at edges in row 10; attention carries that difference to patch 219.
   - `kvImageHighQualityResampling` passes all rows (worst 0.9918 on Mac, 0.9910 on the simulator) for +0.008 ms. The threshold was not loosened.
   - Ask: please update 05 section 2.
2. **Pre-start bridge `awaitingStart`** (not an enumerated state).
   - Without S0 (w2), first launch shows a panel with "Start microscope" / "Try sample photos" instead of prompting for the camera at launch (house-style 11, 01 F1).
   - S0 replaces it in w2.
3. **Sample photos**: until the owner's photos exist, the stub fixture frame is the only sample photo. The app looks for a bundled `SamplePhotos/` folder first.
4. **`-livescopeState` in the app** normalises the fixture Spotlight by the column's own maximum, because the bundled fixture carries no catalog `scale`. Snapshot tests use the catalog `scale`.
5. **T8 screenshot**: the app was installed and launched with `-livescopeState sampleMode` inside a headless simulator (`simctl boot/install/launch/io screenshot/uninstall/shutdown`). Simulator.app was never opened, and the camera was never touched.
   - The first take was covered by a first-boot system notification; the second take is clean.
   - The simulator is shut down again (0 booted).
6. **Shots size** (resolved 2026-11-29): the visual-direction stills were PNG (13 MB). On the conductor's instruction, the unpushed branch history was rewritten so the T7 commit carries JPEG (quality 85, same pixel size) instead, and B's stills were then removed from the tree. The visual-direction folder is now 1.7 MB (the whole shots folder 9.9 MB, was 21 MB), and no visual-direction PNG remains in the branch history. `states/`, the S1 contact sheets and the simulator screenshot are still PNG (8.2 MB together). Snapshot references in `__Snapshots__/` stay PNG because they are test references.

## Tests

| Command | Result |
|-|-|
| `cd app && xcodegen generate && cd Packages/LiveScopeKit && xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,name=iPhone 17'` | pass: 66 tests / 16 suites (LiveScopeKitTests) + 6 / 3 (LiveScopeSnapshotTests, references compared); simulator left shut down |
| `cd app/Packages/LiveScopeKit && swift test` | pass: 66 / 16 + 6 / 3 (snapshots render as a smoke check on macOS; references come from iOS) |
| `cd app && scripts/fetch-artifacts.sh --stub && xcodebuild build -scheme LiveScope -destination 'generic/platform=iOS Simulator' && xcodebuild build -scheme LiveScopeMac && scripts/check-app-bundle.sh --derived-data <dd>` | pass: three `.mlmodelc` + `FeatureCatalog` in both apps |
| `scripts/build-mac.sh` | pass (build only; the app was not launched) |

Visible skips, all intended:
- "no labelled owner fixtures yet (ADR-040)": named top-1 waits for the owner's photos.
- Opt-in suites: `LIVESCOPE_BENCH=1` (latency), `LIVESCOPE_WRITE_SHOTS=1` (stills), `LIVESCOPE_RECORD_FIXTURES=1` (re-records `app/Fixtures` from the stub), `LIVESCOPE_RECORD_SNAPSHOTS=1` (re-records references). Under `xcodebuild`, prefix each with `TEST_RUNNER_`.

Snapshot reference policy: references are recorded on the iOS Simulator at 402x874 @1x, compared per pixel (channel tolerance 8, up to 0.2% of pixels).

## Needs manual check

Owner-only, not run:
- SC1/SC2 on the iPhone 16 Pro: 12/2 with the stub, which gates R1; 12/5 with the real models.
- The first-launch ANE compile time, and whether later launches hit the cache.
- The Mac webcam check: image, overlay, HUD, and mirroring.
- Real camera behaviour: 720p format selection, rotation, interruptions, thermal states and background/foreground. None of these can run in host-less tests.

## Owner script (each install)

12/2 with `scripts/install-device.sh --stub`, 12/5 with `scripts/install-device.sh <real set>`:
1. Open LiveScope, press **Start microscope** and allow the camera. Expected: live view with the HUD within 15 s on first launch (ANE compile), 3 s afterwards. Send: the first-launch wait in seconds.
2. Put the phone on a stand facing a desk for 60 s. Send: a screenshot of the HUD (fps, p50, p95, thermal). The **12/2 result goes to the conductor the same day (SC1 gates R1)**. If p50 > 25 ms, the conductor triggers the 196 stub check: `scripts/install-device.sh --stub-196`.
3. Feel check, one line each: is the overlay too strong or too weak; are taps comfortable. (The rail does not exist until w2.)
4. Mac: run `app/scripts/build-mac.sh`, launch the printed `LiveScopeMac.app`, press **Start microscope** and allow the camera. Expected: the webcam image (mirrored) with the Spotlight overlay and the HUD. Send a screenshot.

## Open questions

1. 05 section 2: adopt high-quality resampling (deviation 1)? Recommended: yes.
2. ~~Visual direction: A or B?~~ Resolved 2026-11-29: the owner approved A "Instrument" (ADR-043). The w1 S1 states already use A's layout and the shared tokens.
3. Mac mirroring: every Mac camera is currently shown mirrored, including Continuity Camera, because AVFoundation reports no position on macOS. Is that acceptable for w1? Recommended: yes; revisit if the owner uses an iPhone as the webcam.
4. ~~Shots folder size~~ Resolved 2026-11-29: the visual-direction stills are JPEG in the branch history and B was removed from the tree (deviation 6).

## Pending owner actions

- `app/Config/Signing.local.xcconfig` with `DEVELOPMENT_TEAM` (copy the `.example`).
- Device installs and the script above on 12/2 (stub) and 12/5 (real).
- The Mac webcam check (script step 4).
- Sample photos (6-12, ADR-037/040) for `SamplePhotos/` and the named top-1 fixtures.

## House-style candidates

- None. The owner gave no corrections during this task. Two gaps against house-style "first draft" are noted in the visual-direction README:
  - No reference boards of shipped apps were collected (Apple Camera, Halide and Measure are named instead).
  - The stills use a synthetic stub frame, so the camera area does not show a real scene.
