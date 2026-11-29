# Report: SC9 under ADR-047, slot overflow at contract 2, SC9b paths

- Worker: livescope-ml, branch `work/ml` (rebased on `origin/main` c8ea14e)
- Date: 2026-11-29
- Status: **done.** All work ran on the Mac (no rental). SC9 passes for both layers under the ADR-047 rule. The SC9b code is implemented and tested; its runs are pending (see below).
- Sets touched: `artifacts/4addb00fe6ff/` (layer 11, the M1 read point per ADR-048) and `artifacts/0740cd2788a8/` (layer 10, for comparison). Outputs only; no model files changed.

## What changed

1. **ADR-047 rule in `causal.py`.**
   - One backward pass through the tail gives `grad_{x_p} p_c`.
   - Each feature's attribution is `A_f = sum_p z_pf * (d_f . grad_{x_p} p_c)`. By first order, `-A_f` is how much `p_c` changes when f is removed.
   - f is the active, non-dense feature with the largest `A_f`.
   - The control is unchanged: matched on mass and active-patch count, with the random-direction fallback.
   - The R1 rule stays available as `livescope causal --rule top-mass`; the default is `attribution`.
   - Known-answer tests (`tests/test_causal.py`) use a linear tail with a closed-form gradient. They check that `A_f` matches the formula and the first-order drop matches the exact ablation, that the two rules pick different features where they should, and that dense or inactive features are excluded.
2. **SC9b**, implemented and tested; runs pending:
   - **Curated demo features:** `causal --demo-features FILE` takes a JSON list or a CSV with `feature_id`, e.g. the owner's `demo-candidates` picks. Every curated feature active in an image is ablated against its matched control. The result is written to `sc9b_demo` in the same `causal.json`.
   - **Related vs unrelated:** `causal --sc9b-labels LABELS_DIR --judge-vllm-python … --judge-model …`.
     - The VLM judges each (shown label, predicted class name) pair once, text only, with strict JSON and one retry.
     - f is the related shown-label feature with the most mass.
     - The control is a matched shown-label feature judged unrelated. There is no random fallback; an image without such a pair is skipped and counted.
     - Output goes to `sc9b_related`. The gate is share >= 0.70, with no margin requirement (design 03 section 9).
   - Tested with a fake judge, both as unit tests and end to end on the stub set.
   - **Pending:** the demo path needs the owner's photos and `demo-candidates` (w3-ml). The related path needs Qwen3-VL on a GPU, so the next rental or w3. No rental was started for it.
3. `stats --download --download-split causal` re-fetches only the 500 causal-subset images.
4. Fixes found while running on the Mac:
   - DataLoader workers hang on macOS, so Mac runs use `--workers 0`. 500 images take about 1-2 minutes per rule.
   - `eval` now reduces each chunk in float32, because MPS has no float64.

## SC9 (500 Open Images causal-subset images)

The images are the exact seeded subset R1 used, re-downloaded to `ml/.cache/oi-causal/` (500 of 500, 156 MB). Feature dense/eligible flags come from the R1 5,000-image stats.

| | **L11 attribution** | L11 top-mass | **L10 attribution** | L10 top-mass |
|-|-|-|-|-|
| Share where f's drop > control's (gate >= 0.80) | **0.986** | 0.518 | **0.972** | 0.520 |
| Median margin (gate >= 0.05) | **0.143** (p25 0.067, p75 0.258) | 0.001 | **0.093** (p25 0.044, p75 0.159) | 0.000 |
| Median drop of p_c: f / control | 0.155 / 0.001 | 0.022 / 0.013 | 0.104 / 0.001 | 0.007 / 0.007 |
| Top-1 flip rate: f / control | 0.474 / 0.080 | 0.198 / 0.170 | 0.366 / 0.060 | 0.152 / 0.140 |
| Matched-control available | 0.970 | 0.860 | 0.986 | 0.892 |
| f's group (G0 / G1 / G2) | 323 / 141 / 36 | 442 / 49 / 9 | 408 / 87 / 5 | 471 / 25 / 4 |
| **SC9 gate** | **pass** | fail | **pass** | fail |

- The top-mass rule re-run on the Mac reproduces the R1 rental numbers exactly (same images, same code).
- **L11 control matching:**
  - Control / f mass ratio: median 0.99, p10-p90 0.76-1.04.
  - Active-patch ratio: median 1.17, p10-p90 0.72-1.77.
  - So the controls are matched on size and spread.
- Under attribution, the top-mass feature has a median rank of 81. The features that move the class are not the biggest ones.
- **Caveat for the writeup (ADR-047):** f is chosen for its attribution to the predicted class, while the control is chosen only for a comparable size and spread. SC9 now tests whether a class-relevant feature matters more than a comparable one. It does not test a randomly chosen feature.
  - So the pass is expected rather than surprising. The informative numbers are the effect sizes: median drop 0.155 vs 0.001, and flip rate 47% vs 8%.
  - SC9b (curated demo features, related vs unrelated labels) is the check that does not select by gradient.
- Example pairs at L11, written as (class, p_original, drop f, drop control):

  | Class | p_original | Drop f | Drop control |
  |-|-|-|-|
  | orange | 0.93 | 0.92 | 0.01 |
  | pizza | 0.89 | 0.85 | -0.03 |
  | butcher shop | 0.82 | 0.80 | -0.10 |

  `examples` in `causal.json` lists ten.

## Slot overflow at contract 2 (26 / 15 / 7)

Measured on the same 500 images (128,000 patch tokens, Open Images, app view). The COCO held-out set that the RISK-18 rule names was destroyed with the rental. Files: `metrics-oi-causal-contract2.json` in each set.

| Group (slots) | L11: p50 / p95 / max active | L11 patches over / mass outside | L10: p50 / p95 / max | L10 patches over / mass outside |
|-|-|-|-|-|
| G0 (26) | 19 / 27 / 79 | 6.2% / **0.6%** | 20 / 28 / 63 | 8.6% / **0.7%** |
| G1 (15) | 9 / 17 / 101 | 9.1% / **10.1%** | 10 / 18 / 55 | 12.9% / **5.5%** |
| G2 (7) | 5 / 10 / 112 | 14.4% / **6.7%** | 4 / 8 / 53 | 8.6% / **4.2%** |

- G0 is fixed: 35-37% of its mass was outside the slots at 8 slots, now under 1%.
- On these Open Images scenes, **L11's G1 (10.1%) and G2 (6.7%) are still above the 5% mass rule**, and L10's G1 is just above (5.5%).
  - At 8/8/16, R1's own Open Images eval already showed more overflow than COCO for G1 (18% vs 13% at L11).
  - So Open Images likely overstates the COCO number, but I could not measure COCO here.
- I am not proposing new slot counts. 26 + 15 + 7 is already at the 48 cap, so the fix would mean either raising the cap or accepting the overflow. That is the conductor's or owner's call.
- Not affected by slot overflow: Spotlight, the ablation and the control read full `z` columns (ADR-024). Overflow only affects ranking.
- Same run, also reported: EV per level on these 500 images is L11 0.622 / 0.776 / 0.814 and L10 0.643 / 0.777 / 0.804. SC13 is L11 0.798 and L10 0.788.

## Files written (outputs only)

- `artifacts/<set>/causal.json`: the ADR-047 rule, with a `caveat` field. It now holds the canonical SC9.
- `artifacts/<set>/causal-topmass-r1.json`: R1's original file, renamed.
- `artifacts/<set>/causal-topmass-mac.json`: the top-mass rule re-run on the Mac.
- `artifacts/<set>/metrics-oi-causal-contract2.json`: overflow at 26/15/7, EV and SC13 on the 500 images.
- `artifacts/<set>/tokens_since_fired.pt`: copied from `ml/runs/r1/L*/`; `eval` needs it.

## Tests

- `cd ml && uv run pytest -q`: 118 passed, 2 skipped (named top-1 waits on the owner's photos, ADR-040).

## Open questions and pending items

- **G1/G2 overflow above 5% on Open Images at L11** (above). Decide whether to raise the 48 cap or accept the overflow. This is the conductor's or owner's call.
- **SC9b demo path:** needs the owner's photos and the `demo-candidates` picks (w3-ml T1). Run: `livescope causal … --demo-features <picks>`.
- **SC9b related path:** needs a GPU for the text judgement. Pending for the next rental or w3, within the cap.

## Readout cross-check for w3-app T1 (2026-11-29)

- **What `demo-image` used** (w1-ml renders in `artifacts/4addb00fe6ff/demo-images/`):
  - PyTorch fp32 on the CPU: backbone, SAE, top-k and tail.
  - Preprocessing: EXIF-upright, centre square crop, PIL Lanczos resize to 224, 8-bit RGB. ImageNet mean/std is applied inside the model.
  - The inputs were regenerated images saved as JPEG quality 92: `generated0-3.jpg` and **`fixture-frame.jpg`, a quality-92 re-save of the fixture frame**. These are not the stub's `fixtures/frame.jpg`, which is quality 95.
- **New: `livescope readout --set SET --stats STATS --images DIR --out JSON`.**
  - Computes the same readout (rail, ablated feature = strongest rail feature, matched control, three probability rows) through two paths:
    - PyTorch fp32 on the CPU.
    - The exported Core ML models: encoder `CPU_AND_NE` → top-k `CPU_ONLY` → tail `CPU_AND_NE`, fp16.
  - Writes both, with per-row max |Δp| over all 1,000 classes, and the SHA-256 of each input.
  - Test: `tests/test_zoom.py::test_readout_cli_compares_pytorch_and_coreml_on_stub`.
- **Reference written:** `artifacts/4addb00fe6ff/readout-coreml.json`. It covers the 5 `demo-image` inputs plus the stub's `fixtures/frame.jpg` (`stub-fixture-frame.jpg`), at all 3 levels. The inputs are kept in `ml/.cache/readout-images/`.
- **PyTorch fp32 vs Core ML fp16, max |Δp| over all images and levels:**
  - original 0.0057
  - ablated 0.0070
  - control 0.0063
  - ablation deltas 0.0032

  The rail and the ablated feature agree at every level. The control differs in 3 of 18 cases, where two candidates sit close in mass.
- **Why the app saw up to 0.031:** most of the gap comes from the input file, not precision. Original row on the same fixture scene:

  | Input | Backend | digital clock | envelope |
  |-|-|-|-|
  | `fixture-frame.jpg` (q92, used by `demo-image`) | PyTorch | 0.260 | **0.158** |
  | `fixture-frame.jpg` (q92, used by `demo-image`) | Core ML | 0.265 | 0.155 |
  | stub `fixtures/frame.jpg` (q95) | PyTorch | 0.272 | 0.140 |
  | stub `fixtures/frame.jpg` (q95) | Core ML | 0.277 | **0.137** |

  The app's 0.13 envelope matches the Core ML reference for the stub frame (0.137) to within ~0.007. The w1 `demo-image` number (0.158) came from the re-saved q92 file.
- **For the app:** compare against the `stub-fixture-frame.jpg` entries (sha256 `43a4d9f8…`) in `readout-coreml.json`, or feed the app the exact files from `ml/.cache/readout-images/`.
