# Report: livescope-r1 (R1 + R2 in one budget-capped rental, ADR-044)

- Worker: livescope-ml, branch `work/ml` (rebased on `origin/main` ee46a4b)
- Date: 2026-11-29
- Status: **done.** One rental (instance **63039299**) did R1 for layers 10 and 11 and R2 labelling for both layers. The instance was destroyed at 03:30 KST. The Mac-side export, parity, review sheets, demo images and bundles are done for both layers.
- **Spend:** $2.126 total. Credit went from $8.285 to **$6.159**, against a $7.00 cap (credit floor $1.29). `vastai show instances` is empty; the watchdog's 03:31 status shows credit $6.159 and no instances.

## Offer and why

Search filter: RTX 5090, 1 GPU, reliability >= 0.98, CUDA >= 12.8, >= 16 effective vCPUs, >= 500 Mbps down, >= 150 GB disk, not CN. I ranked the 31 offers by expected total = dph_total × 5 h + inet_down_cost × 90 GB.

| Rank | Offer | Where | $/h | $/GB down | Down | vCPU | Reliability | Expected total |
|-|-|-|-|-|-|-|-|-|
| **1 (chosen)** | 57903733 | South Korea | 0.601 | 0.0026 | 860 Mbps | 72 | 0.997 | $3.24 |
| 2 | 55086272 | Nevada, US | 0.588 | 0.0039 | 919 Mbps | 24 | 0.998 | $3.29 |
| 3 | 57532638 | New York, US | 0.776 | 0.004 | 875 Mbps | 16 | 0.989 | $4.24 |

Why the top offer:
- It had the cheapest expected total.
- It had 3× the vCPUs of the runner-up. JPEG decoding was the expected bottleneck (spike B), and in practice it was.
- Reliability 0.997, and the copy-back to the Mac was fast.

Setup details:
- On-demand, not interruptible. Checkpoints are model-only with no resume (ADR-034), so an interruption would have meant a restart.
- Image `pytorch/pytorch:2.7.0-cuda12.8-cudnn9-runtime`, 200 GB disk.
- Billed $0.656/h including storage (watchdog `dph_total`).

## Timeline (KST, 2026-11-29)

| Time | Event |
|-|-|
| 00:27 | Instance created. |
| 00:30 | SSH up. It needed the second SSH key registered on the vast.ai account, not the default one. Downloads started. uv env with torch 2.7.0+cu128 installed (sm_120 supported). |
| 00:35 | Open Images R1 subset downloaded (5,497 of 5,500 images, 3 failures). vLLM 0.34.0 env ready. Qwen3-VL-8B-Instruct came from HF in 3 min. |
| 00:35 | CUDA probe: exact BatchTopK 1.7 ms at B=4096 and 5.5 ms at B=8192; backbone to block 11 ran at 7.7k img/s in bf16. |
| 00:40-00:54 | images.cocodataset.org served only ~5-7 MB/s to Korea, so 38 GB would have taken ~1.5 h. |
| 00:54 | Switched `train2017.zip` to the HF mirror `pcuenq/coco-2017-mirror`. Same byte size as the official file (19,336,861,798); ~90 MB/s. |
| 01:05 | train2017 unzipped (118,287 images). unlabeled2017 dropped (see deviations). |
| 01:06-01:38 | Joint training of layers 10 + 11 from one backbone pass: 200M tokens, 48,828 steps, 1,901 s, median ~119k tokens/s. Decode-bound with 40 workers; GPU at 50-70%. |
| 01:38-01:52 | R1 eval, stats, crops, SC9 and SC12 for both layers. Two device bugs were fixed and the script resumed. |
| 01:52-02:40 | R2 for layer 11: stats and crops on the full Open Images validation set (41,594 images), labels, scores, then the marker relabel pass. |
| 02:40-03:28 | R2 for layer 10, same steps. |
| 03:28-03:31 | Copied back (no datasets, no activations), then destroyed the instance. |

## Cost per phase (approximate, at $0.656/h; total measured from credit)

| Phase | Minutes | Cost |
|-|-|-|
| Setup and downloads | 39 | ~$0.43 |
| Training (both layers) | 32 | ~$0.35 |
| R1 eval, stats, crops, SC9, SC12 (both layers) | 14 | ~$0.15 |
| R2 for layer 11 | 48 | ~$0.52 |
| R2 for layer 10 | 48 | ~$0.52 |
| Copy back and destroy | 3 | ~$0.03 |
| **Total (credit delta)** | 184 | **$2.126**, including download and storage charges |

Before starting the second layer's labelling, spent was $1.33 and the estimated remaining work was ~$0.6, so the projected total of ~$2.0 was well under the $6.00 rule.

## Gates per layer

Sets are exported to `artifacts/<sae-id>/`:
- Layer 10: `0740cd2788a8`
- Layer 11: `4addb00fe6ff`

| Gate | Layer 10 | Layer 11 | Target |
|-|-|-|-|
| SC4: EV per level, COCO held-out (512k tokens) | 0.695 / 0.795 / **0.820** | 0.687 / 0.804 / **0.835** | EV_8192 >= 0.75 ✅ |
| EV per level, Open Images (2,000 images) | 0.644 / 0.777 / 0.804 | 0.624 / 0.776 / 0.814 | reported |
| SC4: dead (training window AND held-out) | 0.0% | 0.0% | < 10% ✅ |
| Never fired on held-out COCO | 2.95% | 2.20% | informational |
| SC4: training time | 1,901 s for both layers together | same | <= 8 h ✅ |
| L0 | 31.9 | 31.9 | ~32 |
| Dense (> 15% of patches) | 0.16% | 0.22% | reported |
| SC3: parity on the real models | cos 0.9999 (min 0.9961), top-10 overlap 0.987, tail 24/24 | cos 0.9999 (min 0.9966), top-10 overlap 0.985, tail 24/24 | ✅ |
| Compute plan | encoder 99.3% ANE, top-k all CPU, tail 56/56 ANE, no int concat | encoder 99.3% ANE, top-k all CPU, tail 31/31 ANE | ✅ |
| Mac latency p50 (encoder + top-k / tail ×3) | 5.52 / 1.63 ms | 5.65 / 0.90 ms | proxy only |
| SC13: top-1 agreement with SAE-reconstructed patches, COCO / OI | **0.766** / 0.796 (KL 0.157) | **0.816** / 0.798 (KL 0.132) | >= 0.85 ❌ |
| SC9: ablation beats the matched control | share **0.520**, median margin **0.0003** | share **0.518**, median margin **0.0011** | >= 0.80 and >= 0.05 ❌ |
| SC9 detail | median drop: feature 0.007, control 0.007; control available 89%; flip rate 15% vs 14% | median drop: feature 0.022, control 0.013; control available 86%; flip rate 20% vs 17% | |
| SC12: Map change Coarse vs Fine (median) | **0.713** | **0.654** | >= 0.30 ✅ |
| SC12: Fine-only coverage (median) | **0.176** | **0.182** | >= 0.10 ✅ |
| Coarse/Fine top-5 Jaccard under pure ranking | 0.429 | 0.429 | reported |

**Slot overflow** (COCO held-out; entries are active p50 / p95 / max, then the share of patches over their slots, then the share of activation mass outside the slots):

| Group (slots) | Layer 10 | Layer 11 |
|-|-|-|
| G0 (8) | 19 / 27 / 55, patches 99.8%, **mass 37.4%** | 19 / 26 / 67, patches 99.8%, **mass 35.4%** |
| G1 (8) | 8 / 15 / 45, patches 48%, **mass 14.6%** | 8 / 15 / 71, patches 47%, **mass 13.0%** |
| G2 (16) | 3 / 7 / 28, patches 0%, mass 0% | 4 / 8 / 57, patches 0%, mass 0% |

On Open Images the overflow mass is 39% / 21% / 0.2% for layer 10 and 37% / 18% / 0.7% for layer 11.

**RISK-18 triggers: contract 2 proposal for the conductor.** G0 and G1 are far above the 5% mass rule. The rule's p95 slot counts would be 26 / 15 / 8 (layer 11), which totals 49, one over the 48 cap. Proposed slots: **26 / 15 / 7** (48 total). G2 at 7 slots would sit just below its p95 of 8.

**Why SC9 fails, and a proposal (owner or design decision, not made here):**
- In ~90% of the 500 images (layer 10: 471 G0 / 25 G1 / 4 G2; layer 11: 442 / 49 / 9), the top-mass feature f is a G0 feature.
- G0 features are broad and coarse, and the matched control is usually another G0 feature of similar mass and spread. Removing either one moves the class probability by about the same small amount: median p_original 0.56, median drops 0.007-0.022.
- So the effect exists (layer 11 drop 0.022 against 0.013 for the control) but is not specific at the top-mass pick.
- Options for 06/03 section 9:
  - (a) Choose f by its effect on class c, e.g. activation × gradient of p_c, among non-dense features.
  - (b) Restrict f and the control to G1/G2.
  - (c) Evaluate the curated demo features as SC9b does.
- The demo choreography (06 section 5) already ablates hand-picked object features, so this is a measurement-rule question more than a product one.

## Labelling (R2, both layers)

Model Qwen3-VL-8B-Instruct, vLLM 0.34.0, temperature 0. The prompt is verbatim from 03 section 8.2.

| | Layer 10 | Layer 11 |
|-|-|-|
| Eligible features (not dead, not dense, >= 28 example images in 41,594 images) | 8,033 | 8,033 |
| Label pass: retried / failed after one retry | 61 / 44 | 77 / 52 |
| Labels describing the red marker (first pass) | 1,424 (17.7%) | 1,121 (14.0%) |
| Marker relabel pass: still marker or failed | 43 | 29 |
| Final labelled | 7,946 | 7,952 |
| Scoring: requests; retried (parse); failed after retry | 15,978; 4,878; 0 | 15,962; 4,143; 0 |
| Confidence median | 0.594 | 0.625 |
| Shown labels at threshold 0.6875 / **0.75** / 0.8125 (consistency >= 3) | 1,998 / **971** / 352 | 2,444 / **1,244** / 505 |
| Throughput (vLLM, measured; ~60 prompts/s peak at the start) | labels 19.3 req/s, scores 18.8 req/s | labels 16.1 req/s, scores 19.5 req/s |
| Wall time (stats + crops + labels + scores + relabel) | ~48 min | ~48 min |

- **Throughput measurement:** I took the request rate from vLLM's progress output over the first ~1,200 label prompts (~60 prompts/s), extrapolated the whole layer to ~25 min at about $0.30, and then committed to it. Instead of a separate 500-feature run, I watched the live rate on the full run, which avoided relabelling the same 500 features twice.
- **Marker relabel (deviation from the verbatim prompt):** the VLM often named our red location box ("red square marker" was the most common label). The second pass asks only those features again with one extra sentence ("The red box is only a location marker we drew …") and rescores them. Features still answering with the marker get no label.
- Sample of shown labels (layer 11): "knife handle", "bird beak", "plaid pattern", "label on bottle", "animal's ear", "road lane markings", "grilled meat texture", "water splash", "headlight or taillight" (confidence 0.8125).
- **Shown-label count:** ~1,000-1,250 at 0.75. The design estimated ~3,500, so the catalog has fewer shown labels than planned. The threshold is calibrated against the owner's labelled review (w2 T7, SC6b), not here.

## Layer recommendation (tentative M1, for the owner on 12/5)

**Layer 11, tentatively.** It wins or ties on almost every measured number:
- EV_8192 0.835 vs 0.820.
- SC13 0.816 vs 0.766.
- SC9 feature drop 0.022 vs 0.007 (both fail the gate).
- 1,244 vs 971 shown labels.
- Equal dead and dense fractions and slot overflow.
- SC12 passes for both; layer 10 is a bit higher on Map change (0.713 vs 0.654).

The trade-off against ADR-003: with layer 11 the causal tail has only one transformer block (block 12) before the head instead of two.

SC5, the owner's hand check of 50 features, is not measured yet and decides M1 together with these numbers.

## Mac-side outputs (all under the main checkout's `artifacts/`, not in git)

For each set `0740cd2788a8` (layer 10) and `4addb00fe6ff` (layer 11):
- Models: `LiveScopeEncoder/TopK/Tail.mlpackage`.
- Checkpoint and results: `sae.safetensors`, `config.json`, `metrics.json`, `metrics-openimages.json`, `causal.json`, `zoom.json`.
- Checks: `parity.json` (parity, compute plan, Mac latency).
- `labels/`: `labels.json`, `scores.json`, `relabelled.json`.
- `FeatureCatalog-interim/`: layer 10 36.1 MB, layer 11 36.2 MB. Built from the 5,000-image subset with tiers 4/2. `bundle --check` passes.
- `FeatureCatalog/` (labelled, `interim: false`, threshold 0.75, tiers 4/2 at quality 60, no ladder step needed): layer 10 43.3 MB, layer 11 44.2 MB. `bundle --check` passes; the named top-1 check is skipped because the owner fixtures are not committed yet (ADR-040).
- **Unlabelled M1 review sheets for the owner:**
  - `review/review-m1-layer10.html`: 50 features; 556 non-dead features fall below the 12-image floor.
  - `review/review-m1-layer11.html`: 50 features; 422 fall below the floor.
  - Each has a CSV template next to it. The sheets were written to disk and never opened.
- `demo-images/`: Coarse, Mid and Fine renders of 4 generated images and the fixture frame. The owner photos have not arrived.

Bulky intermediate data is in `ml/runs/` (gitignored, 4.0 GB): R1 and R2 outputs, review crops for ranks 1-28, the easy-negative pool, raw VLM requests and replies, and logs (`ml/runs/logs/`). Sample VLM grids are in `ml/runs/r1/grid-samples/`.

## Code added for this session (committed on `work/ml`, 111 tests passing, 2 skipped)

- `train --layers 10 11`: one backbone pass to block 11, the same sampled patches from both layers, one SAE per layer (`train_many`, `Backbone.forward_layers`). Halves decoding, which was the bottleneck.
- `scripts/probe_cuda.py`, `scripts/r1.sh` (resumable), `scripts/r2.sh`, `scripts/r2-relabel.sh`. The runbook (`ml/README.md`) is updated with the HF COCO mirror, gcc for vLLM, and the R2 steps. Every runbook and script command is checked against `--help`.
- **w2-ml work, authorised for this session:**
  - T1: `stats --make-subset --full`.
  - T2: `label/grids.py` (4x3 label grid, 2x2 outlined full images for G0/G1, numbered 4x4 scoring grid).
  - T3: `label/vlm.py` (verbatim prompt, strict JSON, one retry, the vLLM runner in its own environment), `label/score.py` (disjoint positive halves, same-group hard negatives, easy negatives from a pool of inactive patches, confidence on the 1/32 grid), `label/pipeline.py`, and the `label`/`score` commands.
  - T6: `bundle --labels` (labelled catalog from `labels.json` and `scores.json`).
  - All tested with a fake VLM: `test_label.py` and `test_label_pipeline.py`, which runs label → score → labelled bundle → check on the stub set.
- **Fixes found on the rental:**
  - The shuffle buffer size must be a multiple of the batch size.
  - The eval accumulator now moves its sums to CPU.
  - The random-direction control was created on the wrong device.
  - DataLoader openers must be picklable.
  - A rare feature's frequency rounded to 0, which made it count as dead.

## Deviations

1. **COCO unlabeled2017 was not used.** Training used train2017 only: 116,287 images after the 2,000 held out, so ~13.4 epochs of 14.9M tokens instead of ~6.5 epochs over train + unlabeled. The official server was too slow from Korea, and waiting would have cost ~1.5 h of idle GPU. EV still passes; feature diversity is somewhat narrower than designed.
2. **train2017.zip came from the HF mirror** `pcuenq/coco-2017-mirror`. The size matches the official file exactly, but the content was not hash-checked against the official MD5. Same COCO terms apply; nothing is redistributed.
3. **Marker relabel pass:** an extra sentence on top of the verbatim prompt for the 14-18% of features whose first label described our red box.
4. **Throughput was measured on the live run** (progress rate over the first ~1,200 prompts), not with a separate 500-feature probe.

## Contract 2 (ADR-046, applied 2026-11-29 on the Mac, no rental)

- **Code:** `CONTRACT_VERSION = 2` and `CONTRACT_SLOTS = (26, 15, 7)` now live only in `config.py`. The default `SAEConfig.slots`, the export metadata, the catalog writer, the catalog schema (`contract` const 2) and the tests all read them, so no literal 8/8/16 is left.
- **Migration path:** `livescope export --contract-update SET` does three things:
  - Rewrites the slot counts in the set's `config.json`. `sae_id` hashes only `sae.safetensors`, so it does not change.
  - Re-exports `LiveScopeTopK`.
  - Rewrites only `livescope.contract` and `livescope.slots` on the encoder and tail.

  A test checks that the encoder and tail `weight.bin` hashes stay identical.
- **Sets updated:**
  - Stubs: `stub` and `stub-196`, fully re-exported (deterministic, same ids `4d22b7d5c7b5` and `8c89d4d8d646`).
  - Real sets, through `--contract-update`: `0740cd2788a8` (L10) and `4addb00fe6ff` (L11).
  - Rebuilt catalogs, all `contract: 2`, `slots: [26, 15, 7]`:
    - stub `FeatureCatalog` and `FeatureCatalog-interim` (33.9 MB)
    - L10 interim (36.1 MB) and labelled (43.3 MB)
    - L11 interim (36.2 MB) and labelled (44.2 MB)
- **Checks, all passing:**
  - `test_contract.py`: stub 7/7; both real sets 6 passed, 1 skipped (the fixture frame exists only in stub sets).
  - `export --parity` on all four sets: cos >= 0.9999, top-10 overlap 0.954-0.987, tail 24/24.
  - Compute plan: encoder 99.3% ANE, top-k all CPU, no int concat.
  - `bundle --check` on all 7 catalogs.
  - Full suite: 114 passed, 2 skipped.
- **Top-k Mac latency** (Python `predict()`, `.cpuOnly`, p50):

  | Set | 8/8/16 | 26/15/7 |
  |-|-|-|
  | stub | 0.98 ms | 0.93 ms |
  | L10 | 0.96 ms | 0.99 ms |
  | L11 | 1.00 ms | 0.99 ms |

  No measurable change. Encoder + top-k is now 5.0-5.5 ms p50. The device still needs a check.
- **Overflow at 26/15/7: not recomputed.** The held-out activations (`heldout-L*.npy`) and the COCO and Open Images images stayed on the rental and were destroyed with it, and datasets are not downloaded to this Mac. The ADR-046 basis (p95 counts of 27/26, 15 and 7/8) predicts about 5% of patches above the G0 and G1 slots. It should be measured on the next rental, or on the Mac once the owner photos exist (`eval` on their tokens).

## Blocked / open questions

- **Contract 2 (RISK-18):** applied (see the section above). Overflow at the new slots is still unmeasured.
- **SC9 fails for both layers** at the top-mass rule; options (a)-(c) are above. Owner or design decision.
- **SC13 is below 0.85** for both layers (0.77 / 0.82). This is reported in the causal-credibility argument.
- **w2 T2 grid samples:** resolved by the conductor. Three grids are committed under `docs/plans/livescope-w2-ml.shots/`: the label grid, the outlined full-image grid and the numbered scoring grid of L11 feature 50, re-encoded as JPEG. `ATTRIBUTION.md` lists the author, author URL, original URL and CC BY 2.0 licence for all 32 photo uses, states the modifications, and quotes Google's no-warranty sentence. The scoring grid's image list was reproduced from the seeded trial and matched against the saved grid pixel by pixel. Everything else stays in `ml/runs/`.

## Pending owner actions

1. **12/2 device check** with the stub, or with a real set (SC1).
2. **Demo-scene photos**, with expected classes for 3-4 of them (ADR-037, ADR-040). These enable the named-top-1 checks and the demo images on real scenes.
3. **M1 review sheets** (SC5), ~30 min for both layers: `artifacts/0740cd2788a8/review/review-m1-layer10.html` and `artifacts/4addb00fe6ff/review/review-m1-layer11.html`. Then confirm or change the tentative layer 11.
4. Decide on contract 2 slots and the SC9 measurement rule, through the conductor.
5. Later (w2 T5/T7): the labelled review and threshold calibration (SC6, SC6b). This needs no new rental; all crops and labels are on the Mac.
