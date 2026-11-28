# LiveScope w2-app: catalog, rail, Map, inspector, browser, levels

- Status: draft (awaiting design review and owner go; starts after M1)
- Spec: docs/design/livescope-design.md (parts 01 sections 6-8, 04 section 4, 05 sections 4-7)
- Date: 2026-11-28
- Worker: livescope-app, branch `work/app`
- Base: rebase on `main` after the w1 merge

## Goal
The explorable live view: catalog loading, stabilised feature rail, Map and Spotlight overlays, Matryoshka level control, tap-to-freeze inspector, feature browser and feature detail, with every S1-S4 state designed and snapshotted, plus a debug log export for stability checks.

## Context
- Develop against the stub catalog in `app/Fixtures/` and the stub models; switch to the real catalog when w2-ml T7 lands (expected 12/11).
- Copy and states: [01-product.md](../design/01-product.md) sections 6-8. Stabiliser maths: [05-app-runtime.md](../design/05-app-runtime.md) section 5.

## Scope
- In: `FeatureCatalog` loader (JSON + thumbnail offsets + attributions), `FeatureStabilizer` with presets, Map overlay shader, rail UI, level control, S2 inspector, S3 browser, S4 detail, remaining S1 states (`frozen`, `noFeatures`, `thermalReduced`, `thermalPaused`), debug log export (JSON lines of raw top-5 and rail per frame).
- Out: causal view, Settings/About/Intro, Mac target (w3-app).
- Touches: `app/**`, `docs/plans/livescope-w2-app.report.md`, `docs/plans/livescope-w2-app.shots/`.

## Tasks
1. [ ] T1 `FeatureCatalog`: decode, contract and `saeId` checks, thumbnail access by offset, attribution lookup. Acceptance: `CatalogTests`.
2. [ ] T2 `FeatureStabilizer`: score, EMA, hysteresis, presets, Jaccard logging. Acceptance: `FeatureStabilizerTests` from [07-verification.md](../design/07-verification.md) section 3.
3. [ ] T3 Rail + Map overlay: 5 chips with label, thumbnail, live bar, slot colours; Map shader with slot index and strength textures; chip tap toggles Spotlight. Acceptance: snapshots of rail with 0, 3 and 5 features and long labels, light and dark.
4. [ ] T4 Freeze + S2 inspector: hit testing via `PatchGrid`, patch outline, grouped rows, empty state, Resume. Acceptance: snapshots `default`, `empty`; unit test that a tap maps to the expected slots.
5. [ ] T5 Level control: Coarse/Mid/Fine filtering rail, Map and inspector by slot range; 200 ms cross-fade (150 ms fade under Reduce Motion). Acceptance: unit test of filtering; snapshots per level on one fixture frame.
6. [ ] T6 S3 browser + S4 detail: search, level filter, Show unlabelled, Find in camera, attribution on long-press, `unlabelled` and `dense` states. Acceptance: snapshots of `default`, `noResults`, `catalogMissing`, S4 `default`/`unlabelled`/`dense`.
7. [ ] T7 Remaining S1 states and debug log export (Settings placeholder entry). Acceptance: snapshot per state; log file format documented in the report.
8. [ ] T8 Real catalog integration and device check. Acceptance: builds with the real set; on-device script steps 1-4 in the report (needs manual check).

## Verification
- `cd app && xcodegen generate && xcodebuild test -scheme LiveScope -destination 'platform=iOS Simulator,name=iPhone 17'`
- All snapshot references committed under `docs/plans/livescope-w2-app.shots/` (light and dark).

## Open questions
- Device check on 12/11 (owner, 15 min): needs manual check.
