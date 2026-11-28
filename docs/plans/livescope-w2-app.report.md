# LiveScope w2-app report (partial: T1-T5)

- Plan: [livescope-w2-app.md](livescope-w2-app.md)
- Branch: `work/app` (rebased on `origin/main` c4df9c7, contract 2), local commits only, not pushed
- Date: 2026-11-29
- Status: **T1-T5 done; contract 2 adopted; the real layer-11 set `4addb00fe6ff` is integrated** (host-less tests, both app builds, bundle check). T6-T9 not started.

## Summary

| Task | Result |
|-|-|
| Contract 2 (ADR-046) | `expectedContractVersion` is 2. The production `SlotLayout.contractV1` constant is gone: the layout only ever comes from `livescope.slots` / `livescope.groups`. No 8/8/16 or 32 literal is left in app code or tests; tests use either a non-contract layout or a test-only `SlotLayout.contract2` (26/15/7). Model-backed tests skip with "app/Artifacts holds a contract-N set; fetch a contract-2 set" when a stale set is installed, instead of failing. A stale contract-1 top-k next to contract-2 models is refused with the 01 reason text. |
| Real set integration | `scripts/fetch-artifacts.sh …/artifacts/4addb00fe6ff`: contract 2, slots 26/15/7, layer 11, one SAE id across models and catalog, 1,244 shown labels, 0 dead, 17 dense, `thumbs.bin` 29 MB. `ModelContractTests` pass on it, including a new check that the installed catalog follows every bundle rule (tiers, offsets, JPEG headers, credits). Both apps build with it, and `check-app-bundle.sh` passes. Debug app size: 98 MB iOS, 95 MB Mac (SC11 budget 150 MB). |
| Fixtures | Not re-recorded. The committed stub fixtures keep their recorded contract-1 layout, which they carry in their own data, so they double as a check that nothing assumes slot counts. The fixture catalog moved from `app/Fixtures/FeatureCatalog` to `app/Fixtures/StubCatalog` and is bundled under that name. `-livescopeState` screens therefore keep working when the app's own `FeatureCatalog` is a real set with another SAE id. |
| T1 `FeatureCatalog` | `CatalogBundle` loads `catalog.json`, `thumbs.bin` (memory-mapped), `attributions.json` and `classes.json`, and names the missing or malformed file. Thumbnails are read by offset with their credit. `problems()` checks tiers (0 for dead), offsets, JPEG headers and credit indices. `FeatureCatalog.isEligible` implements 05 section 5.1, including interim eligibility. `ContractCheck` also refuses a catalog for another layer. `fetch-artifacts.sh --stub-interim`. |
| T2 `FeatureStabilizer` | Pure value type: 05 section 5.1 scores, time-based EMA, slot classes (Coarse 5 open; Mid/Fine 3 reserved for the newest group + 2 open), enter/exit/dwell hysteresis per class, immediate re-fill on a level change, SC7 Jaccard (30 s) and SC8 rail changes (5 s). |
| T3 Rail + Map | `RailView` (5 chips: label up to 28 characters, crop or slot-coloured tile, strength bar in the slot colour, border on the Spotlight chip, dashed empty slot); tap toggles Spotlight, long-press calls `openFeature` (S4 in T6). Map shader: nearest slot index, bilinear strength, Okabe-Ito tint, 1 px edge between different slots. `PatchSmoother` (100 ms), `RailPresenter`, rail on screen at most 10 Hz. |
| T4 Freeze + S2 | A tap on the analysed square maps through `PatchGrid` (un-mirrored on Mac) to a patch. The first tap freezes the engine and gives a light haptic (iPhone, the only haptic in 01 section 8); later taps move the selection on the same frozen frame, whose `z` stays alive. A white outline with a dark halo marks the patch. `InspectorRows`: active slots at the level (cumulative), eligible and non-dead features (dense included), grouped Coarse/Mid/Fine, bars `v / scale`, up to 2 crops, filled or hollow confidence dot. Empty copy: "No feature is active on this patch at this level. Try Fine." below Fine. Resume is the sheet's only button. VoiceOver: double-tap on the image inspects the centre patch. |
| T5 Level control | Coarse / Mid / Fine capsule in the top bar (approved direction-A design). A level change re-fills the rail's reserved slots at once, re-filters an open inspector, and redraws the frame on screen, frozen or live. The overlay cross-fades over 200 ms on a level or Spotlight/Map change, eased by the strong ease-out curve (0.23, 1, 0.32, 1) solved exactly, in the shader from both overlays. Rail chips enter and leave their own slot with a 0.25 s critically damped spring, from scale 0.95 + opacity 0 anchored at the top. Under Reduce Motion everything becomes a 150 ms opacity fade. |

## Choices made inside the spec (please confirm or correct)

1. **Scores for every group, eligibility per level** (T2): a level change finds the new group's scores warm, so reserved slots re-fill at once as 05 section 5.3 asks.
2. **Off preset enter ratio 1.0** (T2): otherwise "Off equals raw ranking with reservation" (07 section 3) cannot hold.
3. **Level changes are not counted** in the SC8 rail-change counter.
4. **Reserved slots are positions 0-2, open slots 3-4** at Mid and Fine.
5. **Strength bars relative to the strongest rail member** (floor 0.05).
6. **Rail replaces the w1 Spotlight line** in S1 `live` and `sampleMode`; Map is the default overlay (01 F2).
7. **Inspector as an in-layout bottom sheet, not a system `.sheet`** (T4). It starts just below the analysed square, so the whole square stays visible and tappable while frozen (F3 step 3). A system sheet blocks taps on macOS and is not rasterised by `ImageRenderer` for the snapshots (ADR-031).
8. **No "Ablate" button in S2 yet**: S5 is w3, and a button that does nothing would be a dead control.
9. **Patch outline drawn in SwiftUI over the frame view** rather than in the shader (05 section 4 puts it in the renderer). It looks the same, appears identically in snapshots, and needs no extra texture.
10. **Inspector lists dense features** (the rail excludes them); 01 says S4 notes "not shown in the live rail" for dense features, which implies they appear elsewhere.
11. **Chips grow in their own slot** (scale 0.95, origin at the top, toward the level control) instead of travelling from the level control across the screen (01 F4 step 3). A true flight needs matched geometry between distant views; the slot-local growth keeps the spatial hint and stays cheap.

## Tests

| Command | Result |
|-|-|
| `cd app/Packages/LiveScopeKit && swift test` | pass: 103 tests / 25 suites (LiveScopeKitTests) + 15 / 7 (LiveScopeSnapshotTests) |
| `cd app/Packages/LiveScopeKit && xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,id=76755624-BEF1-4B6F-84BD-341712722A46'` | pass: 103 / 25 + 15 / 7, references compared |
| `scripts/fetch-artifacts.sh --stub` then `swift test` | pass, contract and pipeline suites included: slots decode into their groups with offsets 0/512/2048; slot values equal the exact `z` columns; fixture residual cosines unchanged (worst 0.9918) |
| `scripts/fetch-artifacts.sh …/4addb00fe6ff`, `swift test`, both app builds, `check-app-bundle.sh` | pass |
| `LIVESCOPE_BENCH=1 swift test -c release --filter LatencyBenchmarkTests` (stub, contract 2, M4 Pro) | encoder + top-k p50 3.89 ms / p95 4.06 ms; top-k step 0.59 ms, no slower than with 8/8/16 |

New tests since T3:
- `InspectorTests`: a tap maps through `PatchGrid` to the patch's slots; grouping and sort; cumulative level filter; hidden labels only with Show unlabelled; empty copy.
- `CubicBezierTests`, `OverlayCrossFadeTests` (progress 0, ½ and 1 on synthetic textures).
- `LevelSnapshotTests`: S1 per level on one fixture frame (6 references), rail features within the level's bound, reserved slots hold only the newest group, the Map colours only filled slots.
- `InspectorSnapshotTests`: S2 `default`, `empty`, `frozenSample` (6 references). Also a pixel guard that the rows are actually drawn: it fails if the rows sit in a `ScrollView` that `ImageRenderer` leaves out. That bug happened once in this task and was fixed with `ViewThatFits`, which only scrolls on overflow.
- `ModelContractTests`: the installed catalog follows every bundle rule.

SC10: `pendingStates` no longer holds S1 `frozen` and the three S2 states. Their references exist, and the coverage test passes.

Snapshot references:
- New: S1 `frozen`, S2 ×3, S1 per level ×3, each light and dark.
- Re-recorded: S1 `live` and `sampleMode` (level control in the top bar).
- Other references were byte-rewritten by the re-record but differed by at most 0.013% of pixels; I restored them to avoid churn.
- Review stills (JPEG) are in [livescope-w2-app.shots/](livescope-w2-app.shots/).

## Process notes

- **One commit for T4 and T5.** Their edits interleaved in the same files (screen, view model, presenter) while long simulator runs were going, and splitting hunks non-interactively was not worth the risk. The commit message names both.
- **Simulator destination.** `name=iPhone 17` matches two devices on this Mac; one earlier run picked the wrong one and hung in `simctl diagnose`. All runs since are pinned by id; the plan's Verification line should use an id.
- **Stopped runs.** When I stopped a stale run of mine, `xcodebuild` reappeared as an orphan with my derived-data path. I stopped it as well and shut my simulator down. Two other simulators (iPhone 17 Pro, iPhone 18 Pro) were booted by another session and left alone.

## Needs manual check

- Rail, Map, freeze/inspect and level changes on a real camera feed, iPhone and Mac, now possible with the real layer-11 set. Only fixtures and stub/real models in host-less tests were exercised.
- The cross-fade and chip spring feel (200 ms / 0.25 s): play them on a device, and slowed down, before tuning.
- The light haptic on freeze (iPhone only).

## Open questions

- None blocking. Choices 1-11 are mine within the spec; 1, 2, 5, 7 and 9 may deserve a line in 05.

## Pending

- T6 browser + S4 detail, T7 remaining S1 states and HUD counters, T8 Mac dry run, T9 labelled-catalog device check.
