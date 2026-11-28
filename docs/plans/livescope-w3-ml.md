# LiveScope w3-ml: demo features, final release set, gallery, numbers

- Status: draft (design v1.2-draft; refined before its milestone; awaiting owner go; starts after M2)
- Spec: docs/design/livescope-design.md (parts 03, 06, 08, 12)
- Date: 2026-11-28
- Worker: livescope-ml, branch `work/ml`
- Base: rebase on `main` after the w2 merge

## Goal
Curate the demo features and scenes, produce the final release artefact set with manual labels merged, render `docs/gallery/`, and deliver every number and figure the README, writeup and video numbers card need.

## Context
- The owner's rough photos arrived by 12/2 (ADR-037); an optional re-shoot by 12/13 replaces them for the final sample set.
- Demo scenes need an original top-1 probability >= 0.6 and a clear causal effect ([06-causal-demo.md](../design/06-causal-demo.md) section 5).
- Retraining (rental R3) only if a fallback trigger in [10-risks.md](../design/10-risks.md) fired and R1/R2 have ended.

## Scope
- In: `demo-candidates` sheet on the owner's photos, manual label merge (`labelSource = manual`), final sample photos (resized, EXIF stripped) with their causal readouts as app fixtures, final `artifacts/<sae-id>/` set, `livescope gallery` into `docs/gallery/`, figures, `results.md`, `numbers.json` for the video, attribution completeness check.
- Out: app code; README and writeup text (conductor, w4).
- Touches: `ml/**`, `docs/gallery/**`, `docs/plans/livescope-w3-ml.report.md`, `docs/plans/livescope-w3-ml.shots/`.

## Tasks
1. [ ] T1 `livescope demo-candidates`: for each owner photo, top features by mass with labels and confidence, the causal readout (original top-1 probability, drop, control), at all three levels; static HTML sheet for the owner. Acceptance: sheet path in the report; up to 30 demo features and 3 demo scenes chosen with the owner's CSV.
2. [ ] T2 Manual label merge and final bundle. Acceptance: `bundle --check` passes; manual labels counted in the report.
3. [ ] T3 Sample photos: the final 6-12 images at 1024 px long side, EXIF stripped, plus their causal readouts and named top-1 as fixtures for the app. Acceptance: files and fixture under the release set; sizes recorded.
4. [ ] T4 `livescope gallery`: for each sample photo, overlay PNGs at Coarse, Mid and Fine with top features, and the causal table including the control row; an index markdown; total <= 3 MB. Acceptance: `docs/gallery/` committed; sizes in the report.
5. [ ] T5 Figures, `results.md` and `numbers.json`: metrics table (EV per level, L0, per-group active counts, dead, dense, SC13, parity, SC5, SC6, SC6b, SC9, SC9b, SC12), 3 figures as PNG. Acceptance: every number links to the file it came from.
6. [ ] T6 Attribution check: every thumbnail maps to an attribution entry, every sample and gallery image to "owner". Acceptance: test passes on the final bundle and gallery.
7. [ ] T7 (only on trigger) R3 at the fallback setting, rerun of the affected w1/w2 steps. Acceptance: new gates in the report.

## Verification
- `cd ml && uv run pytest -q`
- `cd ml && uv run livescope bundle --check ../artifacts/<sae-id>/FeatureCatalog`

## Open questions
- R3 needs the owner's explicit approval and only happens on a trigger.
