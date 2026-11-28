# LiveScope w3-ml: demo features, final release set, numbers

- Status: draft (awaiting design review and owner go; starts after M2)
- Spec: docs/design/livescope-design.md (parts 03, 06, 08, 12)
- Date: 2026-11-28
- Worker: livescope-ml, branch `work/ml`
- Base: rebase on `main` after the w2 merge

## Goal
Curate the demo features and scenes, produce the final release artefact set with manual labels merged, and deliver every number and figure the README and writeup need.

## Context
- The owner shoots 12 sample and demo photos by 12/13 (open question 6 in [09-schedule.md](../design/09-schedule.md)); fallback Open Images photos with attribution.
- Retraining (rental R3) only if a fallback trigger in [10-risks.md](../design/10-risks.md) fired at M1 or M2.

## Scope
- In: demo candidate finder on the owner's photos, manual label merge (`labelSource = manual`), sample photo export for the app (resized, EXIF stripped), final `artifacts/<sae-id>/` set, figures (frequency histogram, EV per level, causal examples), `results.md` for the README, attribution completeness check.
- Out: app code; README and writeup text (conductor, w4).
- Touches: `ml/**`, `docs/plans/livescope-w3-ml.report.md`, `docs/plans/livescope-w3-ml.shots/`.

## Tasks
1. [ ] T1 `livescope demo-candidates`: for each owner photo, the top features by mass with labels and confidence, plus a causal readout; output a static HTML sheet for the owner. Acceptance: sheet path in the report; up to 30 demo features chosen with the owner's CSV.
2. [ ] T2 Manual label merge and final bundle. Acceptance: `bundle --check` passes; manual labels counted in the report.
3. [ ] T3 Sample photos: 12 images at 1024 px long side, EXIF stripped, plus their causal readouts as a fixture for the app. Acceptance: files and fixture under the release set; sizes recorded.
4. [ ] T4 Figures and `results.md`: metrics table (EV per level, L0, dead, dense, classifier agreement, parity, SC5, SC6, SC9), 3 figures as PNG. Acceptance: every number links to the file it came from.
5. [ ] T5 Attribution check: every thumbnail and sample image maps to an attribution or to "owner". Acceptance: test passes on the final bundle.
6. [ ] T6 (only on trigger) R3 retrain at the fallback setting, full w2 pipeline rerun. Acceptance: new gates in the report.

## Verification
- `cd ml && uv run pytest -q`
- `cd ml && uv run livescope bundle --check ../artifacts/<sae-id>/FeatureCatalog`

## Open questions
- R3 rental needs the owner's approval and only happens on a trigger.
