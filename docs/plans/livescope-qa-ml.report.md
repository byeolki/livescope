# Report: livescope-qa-ml (ML side of the pre-submission QA)

- Worker: livescope-ml, branch `work/ml` (rebased on `origin/main` 13d2a02)
- Date: 2026-11-29
- Status: **done.** All five steps ran on the Mac only (no rental), headless, under `nice -n 10`.

## 1. Suites and catalog checks

| Command | Result |
|-|-|
| `cd ml && uv run pytest -q` (start of QA) | 119 passed, 2 skipped |
| `cd ml && uv run pytest -q` (after this QA's additions) | **124 passed, 2 skipped**. The skips are the owner-photo named-top-1 checks (ADR-040). |
| `uv run livescope bundle --check <catalog>` on all 7 catalogs: `stub/FeatureCatalog`, `stub/FeatureCatalog-interim`, `stub-196/FeatureCatalog`, `0740cd2788a8/FeatureCatalog`, `0740cd2788a8/FeatureCatalog-interim`, `4addb00fe6ff/FeatureCatalog`, `4addb00fe6ff/FeatureCatalog-interim` | **all pass**. All are `contract: 2`, `slots: [26, 15, 7]`. The named top-1 check is skipped with the ADR-040 reason. |

## 2. Clean-clone README check

I cloned `origin/main` (13d2a02) into `/tmp/livescope-judge` and followed `ml/README.md` "Local use (Mac)" exactly as a judge would. Then I fetched `work/ml` into the same clone and re-ran the updated README verbatim. Full command log: `ml/runs/logs/judge-readme-check.log` (local, gitignored).

| Step (as written on main) | Result |
|-|-|
| `uv sync` | ok |
| `uv run pytest -q` | ok, but **100 passed, 16 skipped**: the contract and parity tests skip because the README exported the stub only after running the tests |
| `uv run livescope --help` | ok |
| `uv run livescope export --stub --out "$ARTIFACTS/stub"` | ok, writes into the clone's own `artifacts/` |
| `uv run livescope bundle --check "$ARTIFACTS/stub/FeatureCatalog"` | ok |
| `uv run livescope demo-image --sae $SET --images <folder> --out <dir>` | **error:** `the following arguments are required: --stats`. A judge has no stats directory; it is an R1 intermediate in the gitignored `ml/runs/`. The README also had no `demo-image` section. |

Fixes (ml-owned, committed):
- `demo-image`, `causal` and `zoom-check` no longer need `--stats`. Without it they read scale, dense, frequency and labels from the set's own `FeatureCatalog/catalog.json`, which is what the app reads. A labelled catalog ranks only shown-label features, like the app's default rail. Commits 64d0b7e (catalog fallback, single photo) and fb780c0 (shown-label rail, README).
- `demo-image` shows catalog labels ("dog nose (#4432)") instead of "Feature #id".
- `--images` accepts a single photo as well as a folder.
- `ml/README.md`:
  - Requirements line (macOS 14+ on Apple silicon, Python 3.12, uv, ~90 MB weights on first run).
  - The stub is exported before `pytest`.
  - A "See the features of a photo (`demo-image`)" section.
  - A "Results and gallery" section.

Re-run of the updated README in the clean clone, verbatim:

| Command | Result |
|-|-|
| `uv sync` | ok |
| `uv run livescope export --stub` | ok |
| `uv run pytest -q` | **121 passed, 2 skipped** |
| `uv run livescope --help` | ok |
| `uv run livescope export --stub --input-size 196` | ok |
| `uv run livescope bundle --check` | ok |
| `uv run livescope demo-image --sae <layer-11 set> --images dog.jpg --level all --out …` | ok, 3 PNGs. The Fine rail matches the app QA's: dog nose, dog's eye, dog's shoulder area, furry animal skin, animal foot or hand. |

**README-level gaps (conductor-owned):**
1. **The release set is not reachable for a judge.** `demo-image` needs the layer-11 set (`4addb00fe6ff`: `sae.safetensors`, `config.json`, `FeatureCatalog/`, about 160 MB with the models). It lives only in the main checkout's gitignored `artifacts/`. The root README needs a download link (a GitHub Release asset, which needs the owner's approval) and the unpack path. `ml/README.md` uses `SET="$ARTIFACTS/4addb00fe6ff"  # or wherever the release set was unpacked`.
2. The root README has no quick start. It should point to `ml/README.md` → "See the features of a photo", and to the app build.
3. The platform note belongs in the root README too: the ml side needs macOS on Apple silicon for Core ML export, parity and compute plans; `demo-image` itself runs on PyTorch CPU.
4. `ml/results/results.md` and `docs/gallery/` cite `artifacts/<sae-id>/…` files. Those resolve only once the release set is published (gap 1).

## 3. Results files (w3-ml T5 scope)

New command `livescope results --set 11=<dir> --set 10=<dir> --out results`. Its outputs:
- `ml/results/numbers.json`: every number with its source file.
- `ml/results/results.md`: the table, project numbers and figures.
- `ml/results/figures/{ev-per-level,sc9-drop-distribution,feature-frequency}.png`: 37-43 KB each, matplotlib in the optional `figures` uv group.
- Inputs that exist only in reports are hand-kept with their source in `ml/results/project-numbers.json`: rental cost $2.126, credit $6.159, iOS Release 94.2 MB. Device numbers are marked "needs manual check".
- Test: `tests/test_results.py`.

The figures use the dataviz reference palette's first two categorical slots (`#2a78d6`, `#eb6834`); `validate_palette.js` passes all checks on the light surface. I looked at each figure and fixed one label collision and one clipped title.

Headline numbers, layer 11 (layer 10 in brackets):

| Metric | Value |
|-|-|
| EV Coarse / Mid / Fine | 0.687 / 0.804 / **0.835** (0.695 / 0.795 / 0.820) |
| L0 | 31.9 |
| Dead | 0% |
| Dense | 0.2% |
| Training (both layers, 200M tokens) | 32 min |
| SC3 patch cosine | 0.9999 (min 0.9966) |
| SC3 top-10 overlap | 0.985 |
| SC3 tail rows agreeing | 24/24 |
| Encoder ops on the Neural Engine | 99.3% |
| SC9, ADR-047 rule: share | **98.6%** (97.2%) |
| SC9, ADR-047 rule: margin | 0.142 (0.093) |
| SC9 drop, feature vs control | 0.155 vs 0.001 |
| SC9 top-1 flips, feature vs control | 47% vs 8% |
| SC9, old top-mass rule: share | 51.8% (52.0%) |
| SC12 Map change | 65.4% (71.3%) |
| SC12 Fine-only coverage | 18.2% (17.6%) |
| SC13 top-1 agreement | 81.6% COCO / 79.8% OI |
| Slot overflow mass at 26/15/7, G0 / G1 / G2 | 0.6% / 10.1% / 6.7% (accepted, ADR-049) |
| Labelled features | 7,952 of 8,033 |
| Shown labels at 0.6875 / 0.75 / 0.8125 | 2,444 / **1,244** / 505 |
| Mac encoder + top-k (p50 / p95) | 5.48 / 6.38 ms |
| Mac tail ×3 (p50) | 0.97 ms |

## 4. Gallery (w3-ml T4 scope)

New command `livescope gallery`. Output in `docs/gallery/`: 13 JPEGs, 0.72 MB total, plus `index.md` and `ATTRIBUTION.md`.

- **The four photos** are the same ones the app QA used, identified by matching the rails in `livescope-visual-v2.report.md` against all 500 cached Open Images causal-subset photos:

  | Photo | Image ID | How it was identified |
  |-|-|-|
  | dog | `716c8c4a707a478a` | Coarse rail = the app's 5 labels |
  | car | `ea3ac8fd6e785008` | Mid rail = the app's 5 labels, in order |
  | forks | `d03b9c37cc6ceda1` | Mid rail = the app's labels |
  | snail | `ed9a50a23df2e446` | the only snail in the subset |

- **Contents:**
  - Each photo is rendered at Coarse, Mid and Fine: Map overlay, the shown-label rail, and the causal table (original, auto-picked ablation, matched control).
  - The dog also gets a Fine render ablating **"dog nose" (#4432)**, the feature on the app's Fine rail.
  - When a label names several features, the one on the Fine rail is chosen. The first render picked #1029 by mass; this was caught by inspection and fixed.
- **Dog nose readout:**

  | Row | American Staffordshire terrier | boxer |
  |-|-|-|
  | Original | 0.60 | 0.30 |
  | Without dog nose | 0.80 | **0.09** |
  | Without the control (yellow maple leaf #486) | 0.59 | 0.31 |

  The top class's probability rises rather than drops, but the boxer reading collapses. That is a clear, specific effect for the demo; the matched control barely moves anything.
- **`ATTRIBUTION.md`:**
  - Lists author, author URL, original URL and CC BY 2.0 for all 4 photos.
  - A "Changes" note: centre-cropped, resized, overlaid, placed next to text panels, JPEG.
  - Google's no-warranty sentence, verbatim.
- Test: `tests/test_zoom.py::test_gallery_renders_levels_ablation_index_and_credits`.

## Needs manual check

- Device latency, fps and stability (SC1, SC7, SC8) on the iPhone 16 Pro. `numbers.json` marks them as not measured.
- The gallery renders are offline Python renders of the app's rules (`demo-image`), not app screenshots.

## Files

- Code: `ml/src/livescope_ml/{results,gallery}.py`. Changed: `cli.py`, `frames.py`, `demo_image.py`. Tests: `tests/test_results.py`, `tests/test_zoom.py`.
- Outputs: `ml/results/**`, `docs/gallery/**`. Docs: `ml/README.md`, this report.
- Local only, not in git: `ml/.cache/oi-causal/` (the 500 photos, incl. the 4 gallery photos) and `ml/runs/subset.csv` (attribution rows used by `gallery`).
