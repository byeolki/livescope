# LiveScope w1-app: camera, engine, overlay skeleton

- Status: draft (awaiting design review and owner go)
- Spec: docs/design/livescope-design.md (parts 02, 04, 05, 07)
- Date: 2026-11-28
- Worker: livescope-app, branch `work/app`
- Base: rebase on latest `main` before starting

## Goal
An xcodegen project with the shared `LiveScopeKit` package, an iOS app that runs the contract-v1 encoder and top-k models (stub first, real later) on live camera frames, draws the analysed frame with a single-feature Spotlight heatmap in Metal, and shows a latency/fps HUD; sample-photo mode for simulator and snapshots; device latency measured by the owner.

## Context
- Runtime design: [05-app-runtime.md](../design/05-app-runtime.md) sections 1-4, 6, 9; contract: [04-model-contract.md](../design/04-model-contract.md).
- Stub models come from w1-ml T7 (`artifacts/stub/`); until then, the worker may export its own throwaway stub with the same contract for local use only (not committed).
- No third-party packages (ADR-013). Swift 6 strict concurrency, iOS 17 / macOS 14.

## Scope
- In: project scaffold, `LiveScopeCore` (PatchGrid, FeatureFrame, LatencyStats, LevelFilter), `LiveScopeEngine` (contract validation, Preprocessor, CameraSource, SamplePhotoSource, FeatureEngine, ThermalMonitor), `LiveScopeRender` (frame + Spotlight), minimal `LiveScopeUI` (S1 with `loadingModel`, `live`, `cameraDenied`, `cameraUnavailable`, `modelError`, `sampleMode`; HUD), snapshot test helper, `scripts/fetch-artifacts.sh`.
- Out: catalog, rail, Map, inspector, browser, levels UI, causal, Mac target (later plans).
- Touches: `app/**`, `docs/plans/livescope-w1-app.report.md`, `docs/plans/livescope-w1-app.shots/`.

## Tasks
1. [ ] T1 Scaffold: `app/project.yml` (iOS app `LiveScope`, `LiveScopeKitTests`, `LiveScopeSnapshotTests`; macOS target stub entry left for w3), local package `Packages/LiveScopeKit` with the four modules, `Fixtures/`. Acceptance: `xcodegen generate` and an empty test pass on the iOS Simulator destination.
2. [ ] T2 Core types: `PatchGrid`, `FeatureFrame` decoding, `LevelFilter`, `LatencyStats`. Acceptance: `PatchGridTests`, `FeatureFrameTests`, `LatencyStatsTests` from [07-verification.md](../design/07-verification.md) section 3 pass.
3. [ ] T3 Capture + preprocessing: `CameraSource` (720p BGRA, 30 fps, rotation, interruptions), `Preprocessor` (centre square, vImage scale into a 3-buffer pool). Acceptance: `PreprocessorTests` pass; BGRA-to-RGB channel order verified with a colour-probe test on the stub model (the [verify] in 05 section 2).
4. [ ] T4 `FeatureEngine` + HUD: actor, encoder on `.cpuAndNeuralEngine` then top-k on `.cpuOnly` with `z` handed over without a Swift copy (try `outputBackings`, record the cost), group offsets added, latest-wins frame dropping, async prediction, `EngineOutput`, `ModelContract` validation, thermal policy, `loadingModel` during first-launch ANE compile (record its duration on device). Acceptance: frame-drop policy test (a slow fake model never queues more than one frame), `ModelContractTests`, `ThermalPolicyTests` pass; HUD shows fps and p50/p95.
5. [ ] T5 Metal renderer: analysed frame via `CVMetalTextureCache`, dimmed outside the square, Spotlight heatmap (16x16 r16Float, colour map) for a feature chosen in a debug picker (highest `featureMax`). Acceptance: snapshot of `sampleMode` with Spotlight on a fixture output, light and dark.
6. [ ] T6 `SamplePhotoSource` and S1 states listed in Scope, with designed copy from [01-product.md](../design/01-product.md) section 7. Acceptance: snapshot per state, light and dark; simulator screenshot via `xcrun simctl io booted screenshot` saved under `docs/plans/livescope-w1-app.shots/`.
7. [ ] T7 `scripts/fetch-artifacts.sh [--stub | <path>]` copying models and catalog into `app/Artifacts/` (gitignored), which `project.yml` adds as bundle resources; swap to the real models when w1-ml T9 lands. Acceptance: the app builds with the stub set and with a real set without code changes.
8. [ ] T8 Device check support: a Debug build the owner can install, and the numbered on-device script in the report ([07-verification.md](../design/07-verification.md) section 5, steps 1-2). Acceptance: script present; device numbers marked "needs manual check" until the owner sends them.

## Verification
- `cd app && xcodegen generate && xcodebuild test -scheme LiveScope -destination 'platform=iOS Simulator,name=iPhone 17'` [verify simulator name with `xcrun simctl list devices`]
- Snapshot reference images and the simulator screenshot committed under `docs/plans/livescope-w1-app.shots/`.
- Never open Simulator.app; boot headless with `xcrun simctl boot` only if a screenshot needs a booted device, and shut it down afterwards.

## Open questions
- On-device p50 latency and fps (SC1, SC2) need the owner's iPhone 16 Pro: needs manual check on 12/2 (stub) and 12/4 (real models).
- Code signing for device installs uses the owner's development team; the worker sets it from an xcconfig the owner provides, never hard-coded.
