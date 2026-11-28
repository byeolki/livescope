# LiveScope w2-ml: labels, confidence, labelled catalog, SC9b

- Status: draft (design v1.2-draft; refined before its milestone; awaiting owner go; starts after M1)
- Spec: docs/design/livescope-design.md (parts 03 sections 7-11, 04 section 4, 06)
- Date: 2026-11-28
- Worker: livescope-ml, branch `work/ml`
- Base: rebase on `main` after the w1 merge

## Goal
For the layer chosen at M1: full Open Images validation statistics and crops, VLM labels with hard-negative held-out confidence, the labelled owner review and its scores (SC6, SC6b, calibrated threshold), the related-versus-unrelated causal evaluation (SC9b), and the labelled catalog bundle in the app by 12/11.

## Context
- Labelling plan and cost: [03-ml-pipeline.md](../design/03-ml-pipeline.md) section 8, [spike-labeling.md](../research/spike-labeling.md) incl. its review addendum.
- `stats`, `crops`, `review build --unlabelled`, `causal`, `zoom-check`, `demo-image` and `bundle --interim` exist from w1-ml; this plan extends them.
- Licence rule: only Open Images images whose `License` is CC BY 2.0; every bundled crop gets an attribution entry.
- GPU work runs in rental R2 (owner approval).
- If the conductor issued contract 2 (slot change) at M1, all exports use it.

## Scope
- In: full-validation listing, VLM grids (128 px with red box, numbered 4x4 scoring grids, outlined full-image grids for G0/G1), `label/vlm.py`, `label/score.py` (hard negatives, 8 + 8 per trial), labelled `review build` (uniform 50 + frequency-weighted 25 + up to 30 demo candidates), `review score` (SC6, SC6b, threshold), `causal --labels` (SC9b), labelled `bundle`, R2 run.
- Out: app code; manual demo-feature curation (w3-ml); retraining (only on a trigger).
- Touches: `ml/**`, `docs/plans/livescope-w2-ml.report.md`, `docs/plans/livescope-w2-ml.shots/`.

## Tasks
1. [ ] T1 Full listing for the chosen layer: all licence-passing Open Images validation images, download script for R2. Acceptance: listing counts in the report; `test_stats.py` still passes. (The stats run itself and its image and token counts are part of T4.)
2. [ ] T2 VLM grids: 4x3 label grid of ranks 1-12; 2x2 outlined full-image grid for G0/G1 features; numbered 4x4 scoring grid of 16 crops. Acceptance: `test_crops.py` checks sizes, box position and that drawn numbers match the shuffle order; a sample of each grid committed under `docs/plans/livescope-w2-ml.shots/`.
3. [ ] T3 `label/vlm.py` + `label/score.py`: vLLM offline batch with the prompt from 03 section 8.2 verbatim, strict JSON parsing with one retry, scoring with 8 held-out positives (ranks 13-28, disjoint halves per trial), 4 hard negatives (top crops of other same-group features) and 4 easy negatives, two trials, confidence on the 1/32 grid. Acceptance: `test_label.py` with a fake VLM covering parse failure, retry, hard-negative sampling and the grid maths.
4. [ ] T4 R2 run (owner approval; <= 4 h, <= $5): full stats and crops, labels, scores, `causal --labels` (SC9b and the same numbers for candidate demo features); the first 500 features measure req/s and the rest is extrapolated. Acceptance: outputs copied back to `ml/runs/<sae-id>/`; image and token counts of the full stats pass (informational dead fraction), measured hours and cost in the report.
5. [ ] T5 Labelled `review build`: uniform 50 eligible, 25 frequency-weighted, up to 30 demo candidates from the owner's photos; per feature label, confidence, 12 top crops and 4 held-out crops. Acceptance: sheet path handed to the owner (the owner opens it; the worker never opens a browser).
6. [ ] T6 Labelled `bundle`: `labelShown` from the calibrated threshold, 4 / 2 / 0 thumbnail tiers with the ladder, `attributions.json`, `classes.json` from the pinned mapping. Acceptance: `bundle --check` passes (schema, tiers, ceiling, named top-1); measured bytes per tier in the report.
7. [ ] T7 `review score` after the owner fills `ml/review/review-<sae-id>.csv`: SC6 (uniform), SC6b (shown labels across samples) and the lowest grid threshold with SC6b >= 85%; rebuild the bundle with that threshold. Re-run `zoom-check` restricted to `labelShown` features (SC12 on what the app shows). Acceptance: numbers in the report; RISK-6 fallback recorded if SC6 < 60% or SC6b cannot reach 85%; RISK-17 recorded if SC12 fails on shown features.

## Verification
- `cd ml && uv run pytest -q`
- `cd ml && uv run livescope bundle --check ../artifacts/<sae-id>/FeatureCatalog`
- SC6/SC6b from `uv run livescope review score ml/review/review-<sae-id>.csv` after the owner fills it.

## Open questions
- Rental R2 needs the owner's explicit approval (12/8, <= 4 h, <= $5).
- The owner needs ~45 min on 12/10 to fill the labelled review CSV.
