# LiveScope w1-ml: pipeline, training, export

- Status: draft (awaiting design review and owner go)
- Spec: docs/design/livescope-design.md (parts 03, 04, 07)
- Date: 2026-11-28
- Worker: livescope-ml, branch `work/ml`
- Base: rebase on latest `main` before starting

## Goal
A Python package that streams DINOv2-S/14-reg layer-10 patch activations, trains the Matryoshka BatchTopK SAE, evaluates it, and exports the contract-v1 encoder, top-k and tail Core ML models with passing parity and compute-plan tests; a stub release set for the app; a one-command vast.ai runbook; then the real training run (rental R1, owner approval) with SC4 measured.

## Context
- Decisions: [03-ml-pipeline.md](../design/03-ml-pipeline.md) sections 1-6 and 10, contract in [04-model-contract.md](../design/04-model-contract.md).
- Spike results to reuse as knowledge (not code): [spike-coreml-export.md](../research/spike-coreml-export.md), [spike-sae-throughput.md](../research/spike-sae-throughput.md).
- Write all code from scratch; do not copy saev, ViT-Prisma or dinov2-coreml.
- Weights download (~90 MB) is allowed once; cache under `ml/.cache/` (gitignored).

## Scope
- In: `ml/` package scaffold, backbone, streaming, SAE, training, eval, export (encoder, top-k, tail, stub), parity and contract tests, runbook, R1 run and its metrics.
- Out: feature stats, crops, labelling, bundle with real labels (w2-ml); app code; repo-wide files.
- Touches: `ml/**`, `docs/plans/livescope-w1-ml.report.md`.

## Tasks
1. [ ] T1 Scaffold: `ml/pyproject.toml` (uv, Python 3.12, torch and coremltools pinned to the versions spike A validated), `src/livescope_ml/`, `tests/`, `livescope` CLI entry with `--help`. Acceptance: `cd ml && uv run pytest -q` passes with one test; `uv run livescope --help` lists the subcommands from [02-architecture.md](../design/02-architecture.md) section 3 (unimplemented ones exit with a clear "not implemented in w1" message).
2. [ ] T2 `backbone.py`: load `dinov2_vits14_reg`, fixed 16x16 position embedding, `forward_to(layer=10)` returning [B, 261, 384], token split helpers, tail forward (blocks 11-12, norm, `layers=1` linear head). Acceptance: `test_backbone.py` (fixed pos-embed equals hub interpolation at 224 within 1e-6; truncated + tail forward equals the full hub model with its linear head on 2 images within 1e-4).
3. [ ] T3 `data/coco.py`, `data/loader.py`, `stream.py`, `extract.py`: COCO listing (train2017 + unlabeled2017, held-out 2,000 by seeded hash), augmentation views, 128-of-256 patch sampling, GPU/CPU ring buffer of configurable size, normalisation fit, extraction to fp16 shards. Acceptance: `test_stream.py` on 8 synthetic images: expected shapes, deterministic with a fixed seed, no token served twice per fill cycle.
4. [ ] T4 `sae.py`: Matryoshka BatchTopK SAE per [03-ml-pipeline.md](../design/03-ml-pipeline.md) section 4 (encode, BatchTopK, inference threshold, prefix decode, decoder norm and gradient projection). Acceptance: `test_sae.py` (exactly B*k kept, unit-norm rows after a step, prefix decode shapes, L0 near k with the inference threshold on held-out synthetic data).
5. [ ] T5 `train.py`: losses (Matryoshka + aux-k), Adam, schedule, clipping, dead tracking, `metrics.jsonl`, checkpoints with full resume. Acceptance: CPU smoke test on synthetic sparse data reaches EV_8192 >= 0.9 within 60 s; kill-and-resume test gives identical metrics for the next 10 steps.
6. [ ] T6 `evaluate.py`: EV per prefix, L0 per group, dead and dense fractions, classifier agreement. Acceptance: unit tests on synthetic data with known answers; `livescope eval --help` matches the runbook.
7. [ ] T7 `export/coreml.py`, `export/parity.py`: encoder, top-k and tail per contract v1 (names, shapes, dtypes, metadata, group-local `indices_g0/1/2`, no int concat in any graph), fp16, iOS 17 target; `MLComputePlan` check that >= 95% of encoder ops prefer the ANE; `export --stub` writes a full stub release set (random SAE, seeded, 8-feature catalog padded to 8,192, grey thumbnails). Acceptance: `test_contract.py` and `test_parity.py` on 8 images (4 photos generated locally + 4 noise): patch cosine mean >= 0.99, top-10 overlap >= 80%, tail top-1 agreement on all 24 rows (batch 3) except documented near-ties; Mac latency per model on its contract compute unit recorded (spike A baseline 5.5 ms encoder + top-k); stub set written to `artifacts/stub/` and its size recorded in the report.
8. [ ] T8 `ml/README.md` runbook: rent (owner), setup, download COCO and Open Images val, train, eval, export, copy artefacts back, destroy instance; expected disk, time and cost per step from spike B. Acceptance: `test_cli_help.py` checks every command and flag in the runbook against `--help`.
9. [ ] T9 R1 run (only after the owner approves the rental; offer filter >= 16 vCPUs, >= 64 GB RAM, >= 150 GB NVMe): time exact CUDA BatchTopK and extraction img/s in the first minutes, train 200M tokens at layer 10 and the spare at layer 11 (ADR-020), eval both, export the real models for both, copy `artifacts/<sae-id>/` back to the Mac. Acceptance: `metrics.json` with EV_8192 >= 0.75, dead < 10%, wall time <= 8 h (gate SC4), or a fallback trigger from [10-risks.md](../design/10-risks.md) recorded with numbers; parity tests pass on the real models.

## Verification
- `cd ml && uv run pytest -q`
- `cd ml && uv run livescope export --stub --out ../artifacts/stub && uv run pytest -q tests/test_contract.py tests/test_parity.py`
- R1 numbers: `artifacts/<sae-id>/metrics.json` summarised in the report.

## Open questions
- Rental R1 needs the owner's approval (date 12/3 in the schedule; <= 4 h, <= $5).
- Mac latency numbers are a proxy only; device latency is measured by w1-app (needs manual check).
