# Report: livescope-w1-ml

- Plan: [livescope-w1-ml.md](livescope-w1-ml.md)
- Worker: livescope-ml, branch `work/ml` (rebased on `origin/main` 652e31f, then on the `.gitignore` fix)
- Date: 2026-11-28
- Status: **T1-T10 done and committed locally. T11 (rental R1) not started**, per the conductor's instruction; it needs the owner's rental approval and the 12/2 SC1 device result.

## Summary

- `ml/` is a uv package `livescope_ml` (Python 3.12, torch 2.7.0, coremltools 9.0) with the `livescope` CLI. Implemented subcommands: `extract`, `train`, `eval`, `stats`, `crops`, `review build --unlabelled`, `causal`, `zoom-check`, `export` (`--stub`, `--sae`, `--parity`), `bundle` (`--interim`, `--check`), `demo-image`. `label`, `score`, `demo-candidates` and `gallery` exit with "not implemented until w2".
- **Contract-v1 stub set** at `artifacts/stub/` (and `artifacts/stub-196/`), handed to livescope-app on 11/28 (T4). The three models:
  - Encoder: 271 of 273 ops prefer the Neural Engine (ANE) (99.3%).
  - Top-k: all ops on CPU.
  - Tail: 56 of 56 ops on the ANE.
  - No graph concatenates integer tensors.
- Extra for w2-app: an interim stub catalog at `artifacts/stub/FeatureCatalog-interim/` (32 MB, `interim: true`, real-format thumbnails of generated images). The app can develop interim mode against it before R1.
- **Parity on the stub** (generated images, since no owner photos yet), Core ML fp16 against PyTorch fp32:
  - Patch cosine: mean 0.99987, min 0.9961.
  - Top-10 overlap: 0.953.
  - Tail: 24 of 24 rows agree on top-1.
  - Compute-plan rules hold.
- The streaming → training → eval → stats → crops → causal → zoom → export → bundle chain runs end to end on CPU on generated data. The CUDA paths (bf16 autocast, the GPU shuffle buffer, exact CUDA BatchTopK) have not run anywhere yet. R1's first-minutes probe in the runbook measures them.
- `ml/README.md` holds the R1 runbook. Every `livescope` command and flag in it is checked against `--help` by `tests/test_cli_help.py`.

## Numbers the plan asks for

- Synset TSV `ml/src/livescope_ml/data/imagenet_synsets.tsv`:
  - SHA-256 `61e6bf481c37ad44d3860aa1a1da7caf836c6dc10854b5baab766e3343e94781`.
  - Source `imagenet_class_index.json` SHA-256 matched the pinned `a1e7a966…767bc`.
  - 1000 sorted wnids, `n01440764 tench` … `n15075141 toilet_tissue`.
  - 998 of 1000 names equal torchvision's bundled list index by index.
- Stub size: `artifacts/stub/` is **84,483,206 bytes (80.6 MiB)**, excluding the later `FeatureCatalog-interim/` (32 MB) and `parity.json`. Breakdown:

  | Item | Size |
  |-|-|
  | Encoder | 41 MB |
  | Top-k | 12 KB |
  | Tail | 8.3 MB |
  | `FeatureCatalog/` | 7.4 MB |
  | `sae.safetensors` (ml side only) | 24 MB |
  | `fixtures/` | 0.3 MB |

- Stub ids (deterministic seed `20261130`): `4d22b7d5c7b5` (224) and `8c89d4d8d646` (196).
- Mac latency on this M4 Pro: Python `predict()`, contract compute units, 10 warmup + 100 runs, under `nice -n 10`, from `artifacts/stub/parity.json`. Spike A's baseline was 5.5 ms for encoder + top-k.

  | Model | p50 | p95 |
  |-|-|-|
  | Encoder (`.cpuAndNeuralEngine`) | 5.20 ms | 6.22 ms |
  | Top-k (`.cpuOnly`) | 0.98 ms | 1.25 ms |
  | **Encoder + top-k** | **6.40 ms** | 8.94 ms |
  | Tail, batch 3 (`.cpuAndNeuralEngine`) | 1.76 ms | 2.20 ms |

  An earlier run the same day gave 5.81 ms for encoder + top-k; the owner was using the machine during both. The encoder now has two more outputs (`featureSum`, `featureCount`) than in spike A. **These are only a proxy for the device.**

## Tests

| Command | Result |
|-|-|
| `cd ml && uv run pytest -q` | **87 passed, 2 skipped** (61 s). The skips are `test_named_top1.py`: "no labelled owner fixtures yet (ADR-040)" |
| `uv run livescope export --stub --out "$ARTIFACTS/stub" && uv run pytest -q tests/test_contract.py tests/test_parity.py` | export ok (`4d22b7d5c7b5`); **9 passed** |
| `uv run livescope bundle --check "$ARTIFACTS/stub/FeatureCatalog"` | "bundle check passed"; named top-1 skipped with the ADR-040 reason |
| `uv run livescope bundle --check "$ARTIFACTS/stub/FeatureCatalog-interim"` | passed |
| `uv run livescope export --parity "$ARTIFACTS/stub"` | exit 0; numbers above |

What each acceptance test covers:
- `test_backbone`:
  - The stem equals `prepare_tokens_with_masks` exactly (max abs diff 0.0) at 224 and 196.
  - Truncated backbone + tail matches the hub `layers=1` classifier within 1e-4 for L = 9, 10 and 11.
- `test_sae`: exactly B·k entries kept, unit-norm decoder rows after a step, prefix decode, held-out L0 within 15% of k.
- `test_contract`:
  - Names, shapes, dtypes and metadata.
  - Slot ordering and group-local ids.
  - `featureSum`/`featureCount` against `z` and PyTorch.
  - Compute plan: ≥ 95% of encoder ops on the ANE; top-k all on CPU; no int concat.
  - Stub catalog schema.
  - Fixture-frame residual cosine ≥ 0.99, and below 0.99 when R and B are swapped (measured 0.74-0.95).
- `test_synsets`: hash, order, torchvision cross-check.
- `test_stream`:
  - Seeded held-out split.
  - Shapes and determinism.
  - No token served twice within a fill cycle or across two cycles.
  - Normalisation gives mean norm √384.
- `test_train`:
  - The schedule has the right shape.
  - A CPU smoke run reaches EV ≥ 0.9 in about 20 s (lr 1e-3 in the test; runs default to 2e-4).
  - A checkpoint reloads with identical outputs.
- `test_eval`:
  - Known answers for EV per prefix, per-group counts, overflow share by patches and by mass, dead (training window AND held-out), dense.
  - SC13 identity gives agreement 1 and KL 0.
- `test_parity`: the gates on the stub, plus latency is reported.
- `test_openimages`, `test_stats`, `test_crops`, `test_bundle`:
  - CC BY 2.0 filter, seeded disjoint subset.
  - Reservoir p99 within 0.15 of the exact value; one example per image.
  - Crop windows.
  - Schema, tiers, ladder, `decoder.f16 = W_dec / c`, classes from the TSV.
  - Stub end to end: stats → crops → review sheet → interim bundle → check.
- `test_causal`, `test_zoom`: known-answer cases (matching rules, random-direction fallback, rail reservation, Map change, Fine-only coverage) and the CLIs on the stub.
- `test_pipeline_cli`: extract → train → eval → `export --sae` on a generated COCO-shaped folder.
- `test_cli_help`: every runbook command and flag exists in `--help`.

Two things I checked by eye that no test covers: a `demo-image` PNG of the fixture frame (Map tint, rail legend, causal table), and the numbers of one parity run.

## Decisions taken inside scope (recorded, no contract change)

1. **Dead means `frequency == 0`** in `catalog.json`. The schema has no dead field; the conductor confirmed this. It is written into `schema/catalog.v1.json`.
2. **Stub catalog tiers:** `thumbTiers {"shown": 2, "other": 0}`. The 8 labelled stub features (`labelSource manual`, ids 6, 44, 459, 984, 1312, 4462, 6283, 6800) have 2 gradient thumbnails each; the other features have none. In the stub, 22.7% of features are dead (never active on the 32 calibration images).
3. **Interim tiers** are `{"shown": 4, "other": 2}` with the size ladder shown 4→3, other 2→1, quality 60→50.
   - A feature with fewer distinct example images than its tier repeats its thumbnails (same JPEG twice), so the tier counts the app checks stay exact.
   - A feature that fired but got no thumbnail (all its images failed to load) is written as dead. The count is printed as `fired_without_thumbnail_written_dead`; it was 0 on the stub.
4. **Fixture preprocessing** = centre square crop of the decoded JPEG, then PIL Lanczos resize. `fixtures/frame.json` records this and the 8 evenly spread patch rows (0, 36, 73, 109, 146, 182, 219, 255 at 224).
5. **Parity top-10 overlap** compares Core ML's slots with PyTorch's slots under the same per-group rule, positive values only. Near-tie means a top-1/top-2 probability gap < 0.02; there were none on the stub.
6. **SC12 Map change:** the denominator is the patches covered at Coarse or at Fine. A patch covered at only one level counts as changed.
7. **`demo-image`** ablates the strongest rail feature at the rendered level, with the matched control or the random-direction fallback.
8. The encoder folds `mu`, `c` and `b_dec` into `W_enc` and `b_enc`, so the graph has no separate normalisation ops.
9. The shuffle buffer stores tokens in fp16 (4M tokens = 3.1 GB, as in design 03) and serves them as fp32.
10. `ml/src/livescope_ml/data/` files from before the `.gitignore` fix were force-added; files added after it were tracked normally.

## Needs manual check

- **iPhone 16 Pro latency and fps (SC1)** on the stub. The Mac's 6.4 ms p50 for encoder + top-k is a proxy only. This is the w1-app device check on 12/2.
- **The CUDA paths have never run:** bf16 autocast, the GPU ring buffer, exact CUDA `torch.topk` over B·8192, DataLoader decode throughput with 16 workers. The R1 probe step (runbook §4) measures them in the first minutes.
- **External facts marked [verify] in the runbook:**
  - Open Images image-info CSV URL, licence string format, `Rotation` sign and the public image URL pattern.
  - COCO zip sizes.
  - Whether the default PyPI torch 2.7.0 wheel supports the RTX 5090; the runbook reinstalls from the cu128 index.
  - The `vastai search offers` query syntax.

## Open questions

- None block w1. If R1 measures any group's slot-overflow mass above 5%, new slot counts go to the conductor as contract 2 (RISK-18). `eval` reports `overflow_mass_share` and `active_p95` per group for that.

## Pending owner actions

1. 6-12 demo-scene photos by 12/2, with the expected ImageNet class (as named in `classes.json`) for 3-4 of them (ADR-037, ADR-040). Raw photos go to `ml/.cache/owner-photos/`. 3-4 are committed, resized to 1024 px with EXIF stripped, to `ml/tests/fixtures/owner-photos/` with `expected.tsv`. The named-top-1 tests and `bundle --check` then run instead of skipping, and parity switches from generated images to those photos.
2. The 12/2 device check with the stub (SC1; through w1-app). If it fails, `artifacts/stub-196/` is already exported for the ADR-039 path.
3. Approve rental R1 (≤ 5 h, ≤ $6) and rent the instance per `ml/README.md` §1. Then T11 runs: layers 10 and 11, or 9, 10 and 11 if SC1 failed.
4. M1 on 12/5: fill in the unlabelled review sheets (`review-m1-layer<L>.html`, written to disk and never opened by the tools), and read SC9, SC12 and the demo images.

## Commits (local only, not pushed)

`git log --oneline origin/main..work/ml`: the T1-T10 feature commits, a perf commit (fp16 shuffle buffer), the runbook docs commit, and this report.

## house-style candidates

- None. This plan had no user-facing work, and the owner made no corrections during it.
