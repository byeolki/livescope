# LiveScope w2-app report (partial: T1-T3)

- Plan: [livescope-w2-app.md](livescope-w2-app.md)
- Branch: `work/app` (rebased on `origin/main` ee46a4b), local commits only, not pushed
- Date: 2026-11-29
- Status: **T1-T3 done against the stub interim catalog**, started early on the conductor's instruction while R1 trains. T4-T9 not started. Integration with the real models and the interim catalog waits for livescope-ml's R1 output.

## Summary

| Task | Result |
|-|-|
| T1 `FeatureCatalog` | `CatalogBundle` loads `catalog.json`, `thumbs.bin` (memory-mapped), `attributions.json` and `classes.json`, and names the missing or malformed file. Thumbnails are read by offset with their photo credit. `problems()` checks per-tier counts (0 for dead features), offsets, JPEG headers and credit indices. `FeatureCatalog.isEligible` implements 05 section 5.1: an interim catalog makes every live, non-dense feature eligible as "Feature #id". `ContractCheck` now also refuses a catalog built for a different layer. `ModelSet` loads the whole bundle. `scripts/fetch-artifacts.sh --stub-interim` installs the stub models with `FeatureCatalog-interim/` as the app's catalog. |
| T2 `FeatureStabilizer` | Pure value type in Core: scores of 05 section 5.1, time-based EMA, slot classes (Coarse: 5 open to G0; Mid and Fine: 3 reserved for the newest group plus 2 open), enter/exit/dwell hysteresis per slot class, immediate re-fill of reserved slots on a level change, SC7 raw top-5 Jaccard over 30 s and SC8 rail changes per 5 s. The slot layout always comes from `SlotLayout` (model metadata); tests run on a non-contract layout (4/8/16 features, 4/4/4 slots) plus a contract-1 check. |
| T3 Rail + Map | `RailView`: 5 chips with label (28 characters, tail ellipsis), crop (slot-coloured tile when a feature has none), live strength bar in the slot's Map colour, a border on the Spotlight chip, and a dashed outline for an empty slot. Tap toggles Spotlight for that feature; long-press calls `openFeature`, which S4 will use (T6). Map overlay: `MapOverlay` picks each patch's strongest rail feature from its exact `z` column ÷ `scale`. The shader reads slot indices from an `r8Uint` texture with nearest lookup, strength from an `r16Float` texture bilinearly, tints with the Okabe-Ito slot hue and darkens a 1 px edge between different slots. `PatchSmoother` applies the 100 ms per-patch EMA. `RailPresenter` joins stabiliser, columns, smoothing and overlay; the view model updates the visible rail at most 10 Hz, and the renderer every output. |

## Choices made inside the spec (please confirm or correct)

1. **Scores for every group, eligibility per level.** The stabiliser keeps `e_f` for eligible features of all groups and applies the level only when filling rail slots, so a level change finds the new group's scores already warm. Otherwise the reserved slots would stay empty until the EMA caught up, and 05 section 5.3 asks for an immediate re-fill.
2. **Off preset uses enter ratio 1.0.** 05 section 5.5 lists no ratio for Off. With 1.3 the "Off equals raw ranking with reservation" test (07 section 3) cannot hold.
3. **Rail changes on a level change are not counted** in the SC8 counter, because the person asked for them.
4. **Reserved slots are positions 0-2, open slots 3-4** at Mid and Fine.
5. **Strength bars are relative to the strongest rail member**, with a floor of 0.05 so one faint feature does not fill its bar. The absolute score of a typical feature is small (mean over 256 patches), so absolute bars would be near empty.
6. **w1 Spotlight line replaced by the rail.** S1 `live` and `sampleMode` now show the rail with the Map overlay by default (01 F2), and the w1 "Spotlight: strongest feature" line is gone. The S1 references were re-recorded for this.

## Tests

| Command | Result |
|-|-|
| `cd app/Packages/LiveScopeKit && swift test` | pass: 93 tests / 22 suites (LiveScopeKitTests) + 9 / 5 (LiveScopeSnapshotTests) |
| `cd app/Packages/LiveScopeKit && xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,id=76755624-BEF1-4B6F-84BD-341712722A46'` | pass: 93 / 22 + 9 / 5, references compared |

New tests:
- `CatalogRulesTests`: interim eligibility, labelled eligibility, tiers, layer mismatch.
- `CatalogTests`: bundle rules, thumbnail access and the missing-file error on the committed fixture.
- `InterimCatalogBundleTests`: the real stub interim bundle, all rules; runs when `fetch-artifacts.sh --stub-interim` has been run.
- `FeatureStabilizerTests` (15):
  - scores, alpha at 30 vs 15 fps, interim and hidden eligibility, reserved slots, Coarse
  - Off equals raw ranking
  - noise keeps a full rail fixed, with the same noise through Off as a control that moves it
  - enter after T_enter and T_dwell, exit after T_exit with immediate refill
  - stable positions, level change, Jaccard, change counter, contract-1 layout
- `MapOverlayTests`, `PatchSmootherTests`, `MapRenderingTests` (tint, empty patches clear, edge only between different slots).
- `RailSnapshotTests`: 0, 3 and 5 features with long labels, light and dark (6 references), plus the 28-character truncation.

Snapshot references:
- S1 `live` and `sampleMode` (light and dark) were re-recorded for the rail and Map; the other four S1 states are unchanged.
- Six rail references were added.
- Review stills are in [livescope-w2-app.shots/](livescope-w2-app.shots/) as JPEG.
- The w1 `states/` stills were left as they were.

Simulator note:
- `name=iPhone 17` now matches two devices on this Mac. One run picked the other device, whose test runner never started, and `xcodebuild` sat in `simctl diagnose` for 10 minutes.
- I stopped that run and pinned the destination by id. The plan's Verification line should use an id, or a model name with only one device.
- Two other simulators (iPhone 17 Pro, iPhone 18 Pro) were booted by another session at 00:17 and 00:27. I did not touch them.

What the fixture stills show:
- The Map tints regions in their slot colours with darker edges; patches without a rail feature stay clear.
- On the stub fixture at Fine, the rail has two empty reserved slots in the middle. Only 8 stub features are labelled, so few G2 features are eligible with the non-interim fixture catalog.
- This is correct behaviour, but it is how an empty reserved slot will look with a sparse catalog. If that reads badly, compacting empty slots to the end is a w2 T5 decision.

## Needs manual check

- The rail and Map on a real camera feed, iPhone and Mac. Only fixtures and the stub models were exercised. The stub SAE is random, so rail content says nothing about quality.

## Open questions

- None blocking. Choices 1-6 above are mine within the spec; the conductor may want 05 section 5 to state 1, 2 and 5.

## Pending

- Real models and interim catalog from R1: run `scripts/fetch-artifacts.sh <set>`, check the contract (a contract-2 slot change needs no code change), and look at the rail on the real catalog.
- T4-T9.
