# LiveScope w3-app: causal view, Mac target, polish

- Status: draft (awaiting design review and owner go; starts after M2)
- Spec: docs/design/livescope-design.md (parts 01, 05 sections 5, 8-10, 06, 07)
- Date: 2026-11-28
- Worker: livescope-app, branch `work/app`
- Base: rebase on `main` after the w2 merge

## Goal
The causal view live on device, the macOS webcam app, intro, settings and about, tuned stabilisation, accessibility, every state snapshotted and the app under the size budget.

## Context
- Causal runtime: [05-app-runtime.md](../design/05-app-runtime.md) section 8, mechanism in [06-causal-demo.md](../design/06-causal-demo.md). Tail contract: [04-model-contract.md](../design/04-model-contract.md) section 3.
- Stabiliser tuning uses the owner's exported device logs (w2-app T7).

## Scope
- In: `Ablation` maths, control picker, `CausalEngine`, S5 with all states, hold-to-compare, S0 intro, S6 settings and about, `LiveScopeMac` target (camera picker, mirrored hit testing, sidebar layout, drag-and-drop and Open Image), stabiliser tuning, VoiceOver labels and rotor, final snapshot sheet, size report.
- Out: video, README (w4).
- Touches: `app/**`, `docs/plans/livescope-w3-app.report.md`, `docs/plans/livescope-w3-app.shots/`.

## Tasks
1. [ ] T1 `Ablation` + control picker + `CausalEngine` (tail batch 3 on every frame while S5 is visible, skipping when busy). Acceptance: `AblationTests`; on the sample-photo fixture, original-row probabilities match w3-ml T3's readout within 0.02.
2. [ ] T2 S5 causal view with `default`, `inactive`, `computing`, `tailError`, hold-to-compare. Acceptance: snapshots per state, light and dark.
3. [ ] T3 `LiveScopeMac` target: window layout, Settings scene, camera discovery and picker, mirroring, sandbox entitlements (camera, user-selected read-only files, no network). Acceptance: `xcodebuild build` for macOS; macOS unit tests for mirrored `PatchGrid`; UI checks listed as needs manual check.
4. [ ] T4 Mac still-image input (drag-and-drop, Open Image...). Acceptance: unit test of image loading into the engine path. (Cut item 1.)
5. [ ] T5 S0 intro, S6 settings and about (credits from [12-licensing.md](../design/12-licensing.md)). Acceptance: snapshots; first launch shows no permission prompt (unit test on the permission flow state machine).
6. [ ] T6 Stabiliser tuning from device logs against SC7/SC8. Acceptance: chosen preset values and the measured numbers in the report; ADR-009 update proposed to the conductor.
7. [ ] T7 Accessibility, final snapshot sheet (every state in [01-product.md](../design/01-product.md) section 7), size report against SC11. Acceptance: SC10 test (no state without a reference) passes; archive size printed.

## Verification
- `cd app && xcodegen generate && xcodebuild test -scheme LiveScope -destination 'platform=iOS Simulator,name=iPhone 17'`
- `cd app && xcodebuild test -scheme LiveScopeMac -destination 'platform=macOS'` (unit tests only, no UI tests)

## Open questions
- Device check on 12/16 (owner, 20 min) and a Mac manual check: needs manual check.
- Mac signing and notarisation depend on open question 3 in [09-schedule.md](../design/09-schedule.md).
