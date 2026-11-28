# LiveScope w2-ml: feature stats, labels, catalog, causal eval

- Status: draft (awaiting design review and owner go; starts after M1)
- Spec: docs/design/livescope-design.md (parts 03 sections 7-10, 04 section 4, 06)
- Date: 2026-11-28
- Worker: livescope-ml, branch `work/ml`
- Base: rebase on `main` after the w1 merge

## Goal
For the trained SAE: feature statistics and top examples on Open Images val, crops and thumbnails, VLM labels with held-out confidence, the owner review sheet and its scores (SC5, SC6), the offline causal evaluation (SC9), a validated catalog bundle, and the still-image `demo-image` CLI.

## Context
- Labelling plan and cost: [03-ml-pipeline.md](../design/03-ml-pipeline.md) section 8, [spike-labeling.md](../research/spike-labeling.md).
- Licence rule: only Open Images images whose `License` is CC BY 2.0; every bundled crop gets an attribution entry.
- GPU work runs in rental R2 (owner approval).

## Scope
- In: `data/openimages.py`, `stats.py`, `crops.py`, `label/vlm.py`, `label/score.py`, `review.py`, `causal.py`, `bundle.py` + JSON Schema, `demo-image` command, R2 run.
- Out: app code; manual demo-feature curation (w3-ml); retraining (w3-ml, only on a trigger).
- Touches: `ml/**`, `docs/plans/livescope-w2-ml.report.md`.

## Tasks
1. [ ] T1 `data/openimages.py` + `stats.py`: listing with licence filter and attribution fields; per-feature counts, frequency, max, `scale` (p99 via reservoir), top 48 examples with one patch per image. Acceptance: `test_stats.py` on synthetic activations (heap correctness, one-per-image, p99 within 2% of numpy on the reservoir).
2. [ ] T2 `crops.py`: 6x6-patch windows from original resolution, VLM crops 128 px with red box, thumbnails 96 px, grids 4x3 and 4x2. Acceptance: `test_crops.py` (border clamping, sizes, box position) and a committed sample grid PNG under `docs/plans/livescope-w2-ml.shots/`.
3. [ ] T3 `label/vlm.py` + `label/score.py`: vLLM offline batch, prompts verbatim from the design, strict JSON parsing with one retry, two-trial balanced accuracy, `labelShown` rule. Acceptance: `test_label.py` with a fake VLM covering parse failure, retry and scoring maths.
4. [ ] T4 R2 run (owner approval): stats, crops, labels, scores, causal eval; first 500 features measure req/s and are extrapolated in the report. Acceptance: outputs copied back to `ml/runs/<sae-id>/`; measured hours and cost in the report.
5. [ ] T5 `review.py`: `review build` static HTML sheet (50 random eligible + up to 30 demo candidates), `review score` from `ml/review/review-<sae-id>.csv`. Acceptance: unit test of score maths; the sheet file path handed to the owner (the owner opens it; the worker never opens a browser).
6. [ ] T6 `causal.py`: SC9 on 500 held-out Open Images images; `causal.json` with share, medians, 10 example pairs. Acceptance: SC9 number in the report, or the R7 fallback recorded.
7. [ ] T7 `bundle.py`: `catalog.json`, `thumbs.bin`, `decoder.f16` (`W_dec / c`), `classes.json`, `attributions.json`; `bundle --check` against `schema/catalog.v1.json` and the 50 MB budget. Acceptance: `test_bundle.py`; real bundle passes `--check`; sizes in the report.
8. [ ] T8 `demo-image`: one photo in, overlay PNG (Map mode of the top 5 features), top features with labels, and the causal readout for the top feature, out. Acceptance: test on a fixture image with the stub set; command documented in `ml/README.md`.

## Verification
- `cd ml && uv run pytest -q`
- `cd ml && uv run livescope bundle --check ../artifacts/<sae-id>/FeatureCatalog`
- SC5/SC6 from `uv run livescope review score ml/review/review-<sae-id>.csv` after the owner fills it.

## Open questions
- Rental R2 needs the owner's approval (12/8, <= 4 h, <= $5).
- The owner needs ~45 min on 12/10 to fill the review CSV.
