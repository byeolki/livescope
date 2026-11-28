# LiveScope w1-ml: pipeline, training, export, early validation

- Status: draft (design v1.1 reviewed; awaiting owner go)
- Spec: docs/design/livescope-design.md (parts 03, 04, 06, 07)
- Date: 2026-11-28
- Worker: livescope-ml, branch `work/ml`
- Base: rebase on latest `main` before starting

## Goal
A Python package that streams DINOv2-S/14-reg patch activations, trains the Matryoshka BatchTopK SAE, evaluates it, and exports the contract-v1 encoder, top-k and tail Core ML models with passing parity and compute-plan tests; a stub release set for the app; minimal stats, crops, unlabelled review sheets, causal eval and zoom check on an Open Images subset; a one-command vast.ai runbook; then rental R1 (owner approval) producing two trained layers with SC4, SC5 inputs, SC9, SC12, SC13 and slot overflow measured, and an interim real catalog for the app by 12/6.

## Context
- Decisions: [03-ml-pipeline.md](../design/03-ml-pipeline.md), contract in [04-model-contract.md](../design/04-model-contract.md), causal mechanism in [06-causal-demo.md](../design/06-causal-demo.md), early-validation rationale in ADR-023.
- Spike results to reuse as knowledge (not code): [spike-coreml-export.md](../research/spike-coreml-export.md), [spike-sae-throughput.md](../research/spike-sae-throughput.md).
- Write all code from scratch; do not copy saev, ViT-Prisma or dinov2-coreml.
- Weights download (~90 MB) is allowed once; cache under `ml/.cache/` (gitignored).
- The owner sends 6-12 rough demo-scene photos by 12/2 (ADR-037); until then use generated fixture images. Photos go in `ml/.cache/owner-photos/` (not committed until the owner approves which ones become sample photos in w3).

## Scope
- In: `ml/` scaffold, backbone, streaming, SAE, training, eval (incl. slot overflow and classifier agreement), export (encoder, top-k, tail, stub), parity and contract tests, `data/openimages.py` with the seeded subset, minimal `stats`, `crops` (thumbnails only, no VLM grids), unlabelled `review build`, `causal` (SC9), `zoom-check` (SC12), `demo-image`, interim `bundle`, runbook, R1 run.
- Out: VLM labelling and scoring, labelled review, SC9b, labelled bundle (w2-ml); app code; repo-wide files.
- Touches: `ml/**`, `docs/plans/livescope-w1-ml.report.md`, `docs/plans/livescope-w1-ml.shots/`.

## Tasks
1. [ ] T1 Scaffold: `ml/pyproject.toml` (uv, Python 3.12, torch 2.7.0 and coremltools 9.0 as validated in spike A), `src/livescope_ml/`, `tests/`, `livescope` CLI entry with `--help`. Acceptance: `cd ml && uv run pytest -q` passes with one test; `uv run livescope --help` lists the subcommands from [02-architecture.md](../design/02-architecture.md) section 3 (w2-only ones exit with a clear "not implemented until w2" message).
2. [ ] T2 `backbone.py`: load `dinov2_vits14_reg`, fixed 16x16 position embedding, the stem in DINOv2's order (patch embed, prepend CLS, add position embedding to CLS + patches, insert registers after CLS), `forward_to(layer)` returning [B, 261, 384], token split helpers, tail forward (remaining blocks, final norm, `layers=1` linear head, passed explicitly). Acceptance: `test_backbone.py`: the stem equals `prepare_tokens_with_masks` elementwise (max abs diff 0.0 as in spike A); truncated + tail equals the hub classifier with `layers=1` on 2 images within 1e-4.
3. [ ] T3 `data/coco.py`, `data/loader.py`, `stream.py`, `extract.py`: COCO listing (train2017 + unlabeled2017, held-out 2,000 by seeded hash), augmentation views, 128-of-256 patch sampling, ring buffer of configurable size, normalisation fit (mean norm `sqrt(384)`), held-out eval set written as one fp16 `.npy`. Acceptance: `test_stream.py` on 8 synthetic images: expected shapes, deterministic with a fixed seed, no token served twice per fill cycle.
4. [ ] T4 `sae.py`: Matryoshka BatchTopK SAE per [03-ml-pipeline.md](../design/03-ml-pipeline.md) section 4. Acceptance: `test_sae.py` (exactly B*k kept, unit-norm rows after a step, prefix decode shapes, L0 near k with the inference threshold on held-out synthetic data).
5. [ ] T5 `train.py`: losses (Matryoshka + aux-k with the 5M-token dead window), Adam lr 2e-4, schedule, clipping, dead tracking, `metrics.jsonl`, model-only checkpoints every 2,500 steps (no resume). Acceptance: CPU smoke test on synthetic sparse data reaches EV_8192 >= 0.9 within 60 s; a saved checkpoint reloads with identical outputs.
6. [ ] T6 `evaluate.py`: EV per prefix, L0 total and per group, per-group active count p50/p95/max, slot overflow (share of patches and of activation mass outside 8/8/16), dead fraction (COCO held-out definition), dense fraction, classifier agreement (SC13). Acceptance: `test_eval.py` on synthetic data with known answers.
7. [ ] T7 `export/coreml.py`, `export/parity.py`: encoder, top-k and tail per contract v1 (names, shapes, dtypes, metadata incl. `livescope.slots`, group-local `indices_g0/1/2`, no int concat in any graph), fp16, iOS 17 target; `MLComputePlan` check that >= 95% of encoder ops prefer the ANE; `export --stub` writes a full stub release set. Acceptance: `test_contract.py` and `test_parity.py` on 8 images (owner photos if they have arrived, else generated, plus 4 noise): patch cosine mean >= 0.99, top-10 overlap >= 80%, tail top-1 agreement on all 24 rows (batch 3) except documented near-ties; Mac latency per model on its contract compute unit recorded (spike A baseline 5.5 ms encoder + top-k); stub set written to `artifacts/stub/` and its size recorded. Deliver the stub set to livescope-app by 12/2 for the first device check.
8. [ ] T8 Early-validation tools: `data/openimages.py` (CSV listing, CC BY 2.0 filter, attribution fields, seeded 5,500-image subset: 5,000 stats + 500 causal); `stats.py` (per-feature counts, frequency, `scale` p99, top 48 one-per-image); `crops.py` (80 px q60 thumbnails, 128 px crops for sheets); `review build --unlabelled` (static HTML, 50 random non-dead features, 12 crops each); `causal.py` (SC9: top-mass f, control matched on mass and active patches, random-direction fallback, `causal.json` with all metrics of 03 section 9); `zoom.py` (`zoom-check`, SC12, Python port of the rail rule); `demo-image` (overlay PNG at a given level, top features, causal table); `bundle --interim` (real thumbnails, `labelSource = none`, `interim: true`, `classes.json` from the pinned mapping, size ladder). Acceptance: `test_stats.py`, `test_crops.py`, `test_causal.py`, `test_zoom.py`, `test_bundle.py` pass on synthetic data and the stub set; `bundle --check` passes on the stub interim catalog, including the named top-1 on 4 fixture photos.
9. [ ] T9 `ml/README.md` runbook: rent (owner), offer filter (>= 16 vCPUs, >= 64 GB RAM, >= 150 GB NVMe, >= 1 Gbps), setup, downloads (COCO, Open Images subset), train both layers, eval, stats, causal, zoom-check, review sheets, export, interim bundles, copy artefacts back, destroy the instance; expected disk, time and cost per step. Acceptance: `test_cli_help.py` checks every command and flag in the runbook against `--help`.
10. [ ] T10 R1 run, only after the owner approves the rental and after the 12/2 SC1 device result: layers 10 and 11 (or 9 and 10 if SC1 failed). Time exact CUDA BatchTopK and extraction img/s in the first minutes. Train 200M tokens per layer, then for both: eval, stats and crops on the subset, SC9, SC12, unlabelled review sheet, `demo-image` on 5 owner photos at 3 levels, export, interim bundle. Copy `artifacts/<sae-id>/` for both back to the Mac. Acceptance: report table per layer with EV per level, L0, per-group active counts and overflow, dead, dense, SC13, SC9 numbers, SC12 numbers, parity on the real models, wall time and cost; review sheet paths handed to the owner for the 12/5 gate; any fallback trigger from [10-risks.md](../design/10-risks.md) recorded with numbers. If overflow mass > 5% in any group, propose new slot counts to the conductor (contract 2).

## Verification
- `cd ml && uv run pytest -q`
- `cd ml && uv run livescope export --stub --out ../artifacts/stub && uv run pytest -q tests/test_contract.py tests/test_parity.py`
- `cd ml && uv run livescope bundle --check ../artifacts/stub/FeatureCatalog`
- R1 numbers: `artifacts/<sae-id>/metrics.json`, `causal.json`, `zoom.json` summarised in the report.

## Open questions
- Rental R1 needs the owner's explicit approval (12/3, <= 5 h, <= $6), and starts only after the 12/2 SC1 device result.
- Mac latency numbers are a proxy only; device latency is measured by w1-app (needs manual check).
- The owner fills the two unlabelled review sheets (~30 min) at the 12/5 gate.
