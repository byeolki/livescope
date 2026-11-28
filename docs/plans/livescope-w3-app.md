# LiveScope w3-app: causal view, intro, settings, polish

- Status: draft (design v1.2-draft; refined before its milestone; awaiting owner go; starts after M2)
- Spec: docs/design/livescope-design.md (parts 01, 05 sections 5, 8-9, 06, 07)
- Date: 2026-11-28
- Worker: livescope-app, branch `work/app`
- Base: rebase on `main` after the w2 merge

## Goal
The causal view on device (frozen and live), intro, settings and about, tuned stabilisation, accessibility, every state snapshotted, the app under the size budget, and a fresh iPhone install for capture.

## Context
- Causal runtime: [05-app-runtime.md](../design/05-app-runtime.md) section 8, mechanism and control in [06-causal-demo.md](../design/06-causal-demo.md). Tail contract: [04-model-contract.md](../design/04-model-contract.md) section 3.
- Stabiliser tuning uses the HUD counters from the owner's device checks (SC7/SC8).
- The Mac target already exists (w1-app) and gets the new screens for free; no Mac-specific work here beyond building and the snapshot check.

## Scope
- In: `Ablation` maths over full columns, control picker (mass and active patches) with the random-direction fallback, `CausalEngine`, S5 with `frozen`, `live`, `inactive`, `computing`, `tailError`, Go live / Freeze, pinned rows and smoothing, hold-to-compare, S0 intro, S6 settings and about (credits and photo-credit list), stabiliser tuning, VoiceOver labels and rotor, final snapshot sheet, size report, reinstall for capture.
- Out: video, README (w4).
- Touches: `app/**`, `docs/plans/livescope-w3-app.report.md`, `docs/plans/livescope-w3-app.shots/`.

## Tasks
1. [ ] T1 `Ablation` + control picker + `CausalEngine` (frozen: once; live: every frame while S5 is visible, skipping when busy). Acceptance: `AblationTests`, `CausalReadoutTests`; on the owner's rough 12/2 photos, original-row probabilities match the w1-ml `demo-image` readouts in `$ARTIFACTS/<sae-id>/` within 0.02 and the named top-1 matches the committed owner fixtures; re-checked against the final w3-ml sample-photo fixtures when they land (12/15).
2. [ ] T2 S5 causal view with all states, Go live / Freeze, pinned rows (>= 1 s), 250 ms probability smoothing, never-empty control row, hold-to-compare (Tier A cut). Acceptance: snapshots per state, light and dark.
3. [ ] T3 S0 intro (Tier B cut), S6 settings and about (credits from [12-licensing.md](../design/12-licensing.md), Google's no-warranty sentence, photo credits from `attributions.json`). Acceptance: snapshots; first launch shows no permission prompt (unit test on the permission flow state machine).
4. [ ] T4 Stabiliser tuning from the 12/11 and 12/16 HUD counters against SC7/SC8. Acceptance: chosen values and measured numbers in the report; ADR-009 update proposed to the conductor.
5. [ ] T5 Accessibility (VoiceOver labels; rotor is a Tier A cut), final snapshot sheet (every state in [01-product.md](../design/01-product.md) section 7, iOS and Mac builds), size report against SC11. Acceptance: the `pendingStates` allowlist is empty and the SC10 coverage test passes; archive size printed.
6. [ ] T6 Capture build: a Debug or Release build the owner reinstalls on 12/17 (provisioning can expire after 7 days, ADR-022), plus the Mac zip from the final commit. Acceptance: installed version confirmed by the owner; zip path in the report.

## Verification
- `cd app && xcodegen generate && cd Packages/LiveScopeKit && xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,name=iPhone 17'`
- `cd app/Packages/LiveScopeKit && swift test` (host-less on macOS; launches no app)

## Open questions
- Device check and rehearsal 2 on 12/16 (owner, 40 min) and the 12/17 reinstall: needs manual check.
