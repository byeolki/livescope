# LiveScope w1-app: camera, engine, overlay skeleton, Mac target, visual direction

- Status: draft (design v1.1 reviewed; awaiting owner go)
- Spec: docs/design/livescope-design.md (parts 01, 02, 04, 05, 07)
- Date: 2026-11-28
- Worker: livescope-app, branch `work/app`
- Base: rebase on latest `main` before starting

## Goal
An xcodegen project with the shared `LiveScopeKit` package and both app targets (iOS and the Mac phone-layout window), running the contract-v1 encoder and top-k models (stub first, real from 12/4) on live camera frames, drawing the analysed frame with an exact single-feature Spotlight heatmap in Metal, a latency/fps HUD, sample-photo mode, the snapshot mechanism with the offscreen renderer, and an owner-approved visual direction; device latency measured by the owner on 12/2 (gates R1).

## Context
- Runtime design: [05-app-runtime.md](../design/05-app-runtime.md); contract: [04-model-contract.md](../design/04-model-contract.md); screens: [01-product.md](../design/01-product.md) section 7.
- Stub models come from w1-ml T7 (`artifacts/stub/`, by 12/2); until then, the worker may export its own throwaway stub with the same contract for local use only (not committed).
- No third-party packages (ADR-013). Swift 6 strict concurrency, iOS 17 / macOS 14.
- Visual direction follows the owner's global taste-pass rules: load `house-style` first, then `apple-native-ui` (native API choices), `apple-design` (motion and material), `write-swift` (language). Project tokens defined here win over skill defaults afterwards.

## Scope
- In: project scaffold with `LiveScope` and `LiveScopeMac`, `LiveScopeCore` (PatchGrid, FeatureFrame, FeatureColumn, LatencyStats, LevelFilter, ScreenState), `LiveScopeEngine` (contract validation, Preprocessor, CameraSource for iOS and Mac, SamplePhotoSource, FeatureEngine with column reads, ThermalMonitor), `LiveScopeRender` (`FrameRendering` with live and offscreen renderers, frame + Spotlight), minimal `LiveScopeUI` (S1 with `loadingModel`, `live`, `cameraDenied`, `cameraUnavailable`, `modelError`, `sampleMode`; HUD), design tokens, snapshot helper and coverage test, `-livescopeState` launch argument, `scripts/fetch-artifacts.sh`.
- Out: catalog UI, rail, Map, inspector, browser, levels UI, causal (later plans); bespoke Mac layout, Mac still input, camera picker (cut).
- Touches: `app/**`, `docs/plans/livescope-w1-app.report.md`, `docs/plans/livescope-w1-app.shots/`.

## Tasks
1. [ ] T1 Scaffold: `app/project.yml` (iOS app `LiveScope`, macOS app `LiveScopeMac` showing the phone layout in a fixed-aspect window with min 430x900 pt, `LiveScopeKitTests`, `LiveScopeSnapshotTests`), local package `Packages/LiveScopeKit` with the four modules, `Fixtures/`. Acceptance: `xcodegen generate`; an empty test passes on an iOS Simulator destination and on macOS; both apps build.
2. [ ] T2 Core types: `PatchGrid` (incl. mirrored mapping), `FeatureFrame` decoding with group offsets and slot layout from metadata, `FeatureColumn`, `LevelFilter`, `LatencyStats`, `ScreenState` enum. Acceptance: `PatchGridTests`, `FeatureFrameTests`, `FeatureColumnTests`, `LatencyStatsTests` from [07-verification.md](../design/07-verification.md) section 3 pass.
3. [ ] T3 Capture + preprocessing: `CameraSource` (iOS: 720p BGRA from `device.formats`, 30 fps, rotation, interruptions; Mac: first available camera via `DiscoverySession`, mirrored display), `Preprocessor` (centre square, vImage scale into a 3-buffer pool). Acceptance: `PreprocessorTests` pass; BGRA-to-RGB channel order verified with a colour-probe test on the stub model.
4. [ ] T4 `FeatureEngine` + HUD: encoder on `.cpuAndNeuralEngine`, top-k on `.cpuOnly`, `z` handed over without a whole copy (try `outputBackings`, record the cost), group offsets added, columns read for requested features, latest-wins frame dropping, async prediction, `EngineOutput`, `ModelContract` validation, thermal policy, `loadingModel` during first-launch ANE compile. Acceptance: frame-drop policy test (a slow fake model never queues more than one frame), `ModelContractTests`, `ThermalPolicyTests` pass; HUD shows fps and p50/p95.
5. [ ] T5 Rendering: `FrameRendering` protocol; live `MTKView` renderer (analysed frame via `CVMetalTextureCache`, dimmed outside the square, Spotlight from the exact column for the feature with the highest `featureMax`); offscreen renderer with the same shaders returning `CGImage`. Acceptance: `FrameRenderingTests` on fixture textures; snapshot of `sampleMode` with Spotlight, light and dark, through the offscreen renderer.
6. [ ] T6 Visual direction checkpoint (ADR-030), due 12/2: tokens (type scale, spacing, chip and rail metrics, the 5-hue colour-blind-checked Map palette, overlay colour map, light and dark surfaces) and composed stills of S1 `live` and an S2 mock from fixtures, on iPhone and in the Mac window, light and dark, saved under `docs/plans/livescope-w1-app.shots/visual-direction/` with a short rationale. Acceptance: the owner approves or corrects on 12/2; w2 screens use only the approved tokens; corrections the house-style skill did not foresee go under "house-style candidates" in the report.
7. [ ] T7 `SamplePhotoSource`, S1 states listed in Scope with copy from [01-product.md](../design/01-product.md) section 7, snapshot mechanism (references in `app/Packages/LiveScopeKit/Tests/__Snapshots__/`, coverage test over `ScreenState` that fails on a missing light or dark reference), `-livescopeState <state>` launch argument with fixture data. Acceptance: snapshot per in-scope state, light and dark; one composed simulator screenshot via `xcrun simctl io booted screenshot` saved under the plan's shots folder; contact sheet copied there.
8. [ ] T8 Artefacts: `scripts/fetch-artifacts.sh [--stub | <path>]` copying the three `.mlpackage` and the catalog into `app/Artifacts/` (gitignored); `project.yml` puts the models in both app targets' Sources phase so Xcode compiles them to `.mlmodelc` (or the script compiles them with `xcrun coremlcompiler compile` if xcodegen treats them as resources [verify]); the app targets resolve model URLs and pass them into the engines. Acceptance: the built `.app` (iOS and Mac) contains three `.mlmodelc` directories; the app builds with the stub set and with a real set without code changes.
9. [ ] T9 Device check support: a Debug build the owner installs on 12/2 (stub) and 12/4 (real models), and the numbered on-device script in the report ([07-verification.md](../design/07-verification.md) section 5, steps 1, 2 and 6). Acceptance: script present; device numbers marked "needs manual check" until the owner sends them; the 12/2 SC1 result is reported to the conductor the same day because it gates R1.

## Verification
- `cd app && xcodegen generate && xcodebuild test -scheme LiveScope -destination 'platform=iOS Simulator,name=iPhone 17'` [verify the simulator name with `xcrun simctl list devices`; snapshots use a fixed 402x874 pt size regardless]
- `cd app && xcodebuild test -scheme LiveScopeMac -destination 'platform=macOS'` (unit tests only, no UI tests)
- Snapshot references in `app/Packages/LiveScopeKit/Tests/__Snapshots__/`; contact sheet and the simulator screenshot under `docs/plans/livescope-w1-app.shots/`.
- Never open Simulator.app; boot headless with `xcrun simctl boot` only for the screenshot, and shut it down afterwards.

## Open questions
- On-device p50 latency and fps (SC1, SC2) need the owner's iPhone 16 Pro: needs manual check on 12/2 (stub, gates R1) and 12/4 (real models).
- Code signing for device installs uses the owner's Apple Development identity; the worker sets the team from an xcconfig the owner provides, never hard-coded.
- The Mac build runs unsigned for judges (ADR-022); the dry run on a second Mac is in w2-app.
