# LiveScope w2-app: catalog, level-aware rail, Map, inspector, browser, levels

- Status: draft (design v1.2-draft; refined before its milestone; awaiting owner go; starts after M1)
- Spec: docs/design/livescope-design.md (parts 01 sections 6-8, 04 section 4, 05 sections 4-7 and 10)
- Date: 2026-11-28
- Worker: livescope-app, branch `work/app`
- Base: rebase on `main` after the w1 merge

## Goal
The explorable live view on iOS and Mac: catalog loading, the stabilised level-aware feature rail, Map and Spotlight overlays from exact columns, the Matryoshka level control, the tap-to-freeze inspector, feature browser and feature detail, every S1-S4 state designed and snapshotted with the approved tokens, HUD stability counters, and a Mac unsigned-zip dry run.

## Context
- From 12/6 develop against the interim real catalog of the chosen layer (real thumbnails, "Feature #id" labels); switch to the labelled catalog when w2-ml T7 rebuilds it with the calibrated threshold (12/11). Unit and snapshot tests stay on `app/Fixtures/`.
- If the conductor issued contract 2 (slot change) at M1, rebase first; the slot layout is read from model metadata.
- Copy and states: [01-product.md](../design/01-product.md) sections 6-8. Stabiliser and rail rules: [05-app-runtime.md](../design/05-app-runtime.md) section 5. Tokens: the ones approved at the w1 visual-direction checkpoint.

## Scope
- In: `FeatureCatalog` loader, `FeatureStabilizer` (one tuned preset, Off in debug, slot classes per level), Map overlay shader, rail UI, level control, S2 inspector, S3 browser, S4 detail, remaining S1 states (`frozen`, `noFeatures`, `thermalReduced`, `thermalPaused`), HUD debug counters (raw Jaccard over 30 s, rail changes per 5 s), Mac zip dry run.
- Out: causal view, Settings/About/Intro (w3-app).
- Touches: `app/**`, `docs/plans/livescope-w2-app.report.md`, `docs/plans/livescope-w2-app.shots/`.

## Tasks
1. [ ] T1 `FeatureCatalog`: decode, contract and `saeId` checks, `interim` flag, thumbnail access by offset, per-tier counts, attribution list. Acceptance: `CatalogTests`.
2. [ ] T2 `FeatureStabilizer`: score, EMA, slot classes (Coarse 5 open; Mid 3 reserved G1 + 2 open; Fine 3 reserved G2 + 2 open), hysteresis per slot class, immediate re-fill on level change, Jaccard and rail-change counters. Acceptance: `FeatureStabilizerTests` from [07-verification.md](../design/07-verification.md) section 3.
3. [ ] T3 Rail + Map overlay: 5 chips with label, thumbnail, live bar, slot colours; Map shader from rail-feature columns; chip tap toggles Spotlight; chip long-press opens S4. Acceptance: snapshots of rail with 0, 3 and 5 features and long labels, light and dark.
4. [ ] T4 Freeze + S2 inspector: hit testing via `PatchGrid`, patch outline, grouped rows with bars normalised by `scale` and up to 2 crops, empty state, Resume; the frozen frame keeps its `z`. Acceptance: snapshots `default`, `empty`; unit test that a tap maps to the expected slots.
5. [ ] T5 Level control: Coarse/Mid/Fine filtering for inspector and Map, reserved rail slots, 200 ms cross-fade (150 ms fade under Reduce Motion). Acceptance: unit test of filtering and reservation; snapshots per level on one fixture frame.
6. [ ] T6 S3 browser + S4 detail: search, level filter, Show unlabelled, Find in camera (exact column Spotlight), `unlabelled` and `dense` states, up to 4 crops (2 unlabelled), confidence copy on the 1/32 grid. Acceptance: snapshots of `default`, `noResults`, `catalogMissing`, S4 `default`/`unlabelled`/`dense`.
7. [ ] T7 Remaining S1 states and HUD counters. Acceptance: snapshot per state; `pendingStates` shrinks to the S0, S5 and S6 states and the SC10 coverage test passes.
8. [ ] T8 Mac dry run: archive `LiveScopeMac`, zip it unsigned, and check on a second user account or Mac that right-click > Open and `xattr -dr com.apple.quarantine` both work, that camera permission is asked once, and how long the first ANE compile takes. Acceptance: steps and observations in the report (the second-Mac part is a needs-manual-check item if the owner must do it).
9. [ ] T9 Labelled catalog integration and device check on 12/11 (with rehearsal capture 1 and the screen-recording fps check). Acceptance: builds with the labelled set; on-device script steps 1-4 and 6 in the report (needs manual check).

## Verification
- `cd app && xcodegen generate && cd Packages/LiveScopeKit && xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,name=iPhone 17'`
- `cd app/Packages/LiveScopeKit && swift test` (host-less on macOS; launches no app)
- Snapshot references in `app/Packages/LiveScopeKit/Tests/__Snapshots__/`; contact sheet under `docs/plans/livescope-w2-app.shots/`.

## Open questions
- Device check and rehearsal on 12/11 (owner, 30 min): needs manual check.
- The second-Mac launch check may need the owner's hands.
