# 07 Testing and verification matrix

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). All automated checks are background-safe (headless, no windows, no focus): Python tests via `uv run pytest`, Swift via `xcodebuild test` on an iOS Simulator destination and on macOS, snapshots rendered off-screen with `ImageRenderer`. Swift test targets live in the `LiveScopeKit` package and are host-less logic tests (no `TEST_HOST`), so no test run launches an app, opens a window or triggers a camera prompt; tests use a fake `CaptureSource` and never touch a real camera (ADR-042). Tests that need models load them from `app/Artifacts/` through a path injected at build time, compile them with `MLModel.compileModel(at:)`, and skip with a clear message when `fetch-artifacts.sh --stub` has not run. Nothing in this matrix opens Simulator.app, a browser or a window; on-device checks are done by the owner from a numbered script.

## 1. Test layers

| Layer | Tool | Runs where | Owner |
|-|-|-|-|
| ML unit | pytest, CPU, synthetic data | Mac (worker) | livescope-ml |
| ML parity and contract | pytest + coremltools predict, 8 images | Mac (worker) | livescope-ml |
| ML run metrics | `livescope eval`, `stats`, `causal`, `zoom-check`, `review score` | rented 5090 (R1, R2), outputs copied back | livescope-ml (owner approves each rental) |
| App unit | Swift Testing in `LiveScopeKitTests` | `xcodebuild test` on an iOS Simulator destination + macOS | livescope-app |
| App contract | `ModelContractTests` with stub models | same | livescope-app |
| App snapshot | `LiveScopeSnapshotTests`: screens rendered with the offscreen frame renderer (05 section 4) and `ImageRenderer`, light and dark, at a fixed iPhone 16 Pro logical size (402x874 pt) independent of the simulator model; sheet content views (S2, S3) rendered directly | iOS Simulator destination, headless | livescope-app |
| Simulator screenshots | debug launch argument `-livescopeState <state>` with fixture data, captured by `xcrun simctl io booted screenshot` (no Simulator.app) for the owner's composed review sheet | headless simulator | livescope-app |
| Visual review | composed stills (light and dark) of S1 and S2 at the w1 visual-direction checkpoint, then the full snapshot contact sheet each week | owner | livescope-app, owner |
| On device | numbered script, HUD counters | owner's iPhone 16 Pro | owner (needs manual check) |
| Mac app manual | numbered script | owner's Mac | owner (needs manual check) |

Snapshot references live in one folder, `app/Packages/LiveScopeKit/Tests/__Snapshots__/`, named `<screen>-<state>-<light|dark>.png`. A coverage test enumerates every state in [01-product.md](01-product.md) section 7 (from the `ScreenState` enum) and fails if any state lacks a light or dark reference, except states in a checked-in `pendingStates` allowlist. The allowlist is staged: after w1-app it holds every state except the six S1 states in w1 scope; w2-app shrinks it to the S0, S5 and S6 states; w3-app empties it. SC10 is met when the allowlist is empty. Mac stills (visual direction, contact sheets) come from `ImageRenderer` at 430x900 pt in a macOS unit test, never from a launched app. Each plan's `docs/plans/<slug>.shots/` folder gets a contact sheet copy, not the references.

## 2. Gate and criterion mapping

| Criterion | Automated check | Manual check | Plan |
|-|-|-|-|
| SC1 encoder + top-k p50 <= 25 ms | Mac latency benchmark per model on its contract compute unit (proxy, reported; spike A baseline 5.5 ms); `LatencyStats` percentile unit test | HUD p50/p95 over 60 s, static scene, phone at room temperature, screenshot sent back; 12/2 with stub models (before R1), 12/5 with real models | w1-ml, w1-app |
| SC2 loop >= 20 fps (15-20 fps runs the ladder) | frame-drop policy unit test (engine drops while busy, never queues more than one) | HUD fps over 60 s, live view, Map overlay on; repeated in S5 live | w1-app, w3-app |
| SC3 parity | `test_parity.py`: residual patch cosine mean >= 0.99 (min reported), top-10 overlap >= 80%, tail logits top-1 agreement on 24 rows; stem equals `prepare_tokens_with_masks` | - | w1-ml |
| SC4 SAE quality | `test_sae.py` on synthetic sparse data (EV >= 0.9 in CPU budget); real run `metrics.json` EV_8192 >= 0.75, dead < 10% (COCO held-out definition), wall time <= 8 h | owner reads the metrics summary | w1-ml |
| Slot overflow (contract) | `eval` per-group active-count p95 and overflow mass share; > 5% triggers contract 2 | conductor decision at M1 | w1-ml |
| SC5 meaningful >= 60% | `review score` on the unlabelled M1 sheet, per layer | owner fills 2 x 50 rows (~30 min) | w1-ml |
| SC6 label accuracy >= 60% | `review score` (uniform sample) | owner fills the M2 CSV (~45 min) | w2-ml |
| SC6b shown labels >= 85% | `review score` over all three samples; calibrates the threshold | same CSV | w2-ml |
| SC7 raw Jaccard >= 0.6 | stabiliser unit test computes Jaccard correctly on a scripted sequence | HUD debug counter after 30 s on a static scene (phone on a stand), screenshot | w2-app (counter), w3-app (tune) |
| SC8 rail changes <= 1 per 5 s | stabiliser unit tests: scripted noisy sequence keeps the rail fixed; a sustained new feature enters after `T_enter`; level change re-fills reserved slots at once | same 30 s static run, HUD counter | w2-app, w3-app |
| SC9 causal specificity | `livescope causal` on 500 images, both layers: share >= 80%, median drop margin >= 0.05, control-available rate, mass and spread distributions | owner reads `causal.json` summary at M1 | w1-ml |
| SC9b related vs unrelated | `livescope causal --labels` | owner watches S5 on 3 demo scenes (frozen and live) | w2-ml, w3-app |
| SC10 every state snapshotted | coverage test over the state enum with the staged `pendingStates` allowlist (empty at M3); references in the single folder | owner reviews the contact sheet | w1-app (mechanism), w2-app, w3-app |
| SC11 app <= 150 MB | `bundle --check` size ceiling; archive size printed by a script | - | w3-app |
| SC12 zoom visible | `livescope zoom-check` on 200 images, both layers | owner eyeballs `demo-image` output of 5 photos at 3 levels at M1 | w1-ml |
| SC13 classifier agreement (reported) | `eval` top-1 agreement and KL with reconstructed patch tokens | - | w1-ml |
| Class names correct | `bundle --check` and `CatalogTests`: named top-1 on fixture photos equals the hand-checked class | - | w1-ml (interim), w2-ml, w3-app |

## 3. Unit test inventory (app)

- `PatchGridTests`: centre square for 1280x720 and 720x1280; tap mapping at corners and centre; mirrored mapping on Mac; points outside the square return nil.
- `PreprocessorTests`: a synthetic BGRA buffer with a known pattern crops and scales to the expected 224x224 pixels (tolerance 2/255); pool reuse does not allocate per frame; the stub set's fixture frame through `Preprocessor` and the stub encoder gives `residual` rows within cosine 0.99 of the shipped PyTorch rows (channel order, crop and scale).
- `FeatureFrameTests`: decoding of `indices_g0/1/2` + `values` fixtures with group offsets 0 / 512 / 2048 added, empty (zero-valued) slots ignored, slot layout read from metadata, level filter keeps slot ranges 0-25 / 0-40 / 0-47 (contract 2, from metadata).
- `FeatureColumnTests`: a single column read from a fixture `z` equals the reference values at stride 8192; columns survive while the frame is frozen.
- `FeatureStabilizerTests`: with an interim catalog every non-dead, non-dense feature is eligible and labelled "Feature #id"; time-based alpha at 30 and 15 fps gives the same e after 1 s; hysteresis enter/exit/dwell timings per slot class; reserved slots at Mid/Fine hold only newest-group features; slot positions stable; dense features excluded; Off equals raw ranking with reservation.
- `LatencyStatsTests`: p50/p95 on known sequences, ring buffer wrap.
- `AblationTests`: subtracting `z_pf * d_f` over a full column on a fixture residual matches a precomputed result, including patches outside the slots; control picker filters on `featureSum` and `featureCount`, respects the mass and active-patch windows and the 2 s hold, and reads only the winner's column; the random-direction fallback is deterministic per feature and has length `1 / c`; the control row is never empty.
- `CausalReadoutTests`: live rows stay pinned to the original top 3 for >= 1 s; probability smoothing at `tau = 250 ms`; frozen readout computed exactly once.
- `CatalogTests`: decode fixture catalog, thumbnail offsets read valid JPEG headers, per-feature thumbnail counts match the catalog's `thumbTiers` (0 for dead), `interim` flag decoded, named top-1 on the committed owner fixtures (skips with the ADR-040 reason until present), mismatch produces a reason naming both ids.
- `ModelContractTests`: stub encoder, top-k and tail load from `app/Artifacts/` with their fixed compute units; input and output names, shapes, dtypes (incl. `featureSum`, `featureCount`) and metadata as in [04-model-contract.md](04-model-contract.md); `z` is handed from encoder to top-k without a whole copy. The built `.app` containing three `.mlmodelc` directories is checked by `app/scripts/check-app-bundle.sh` after the build, not by a unit test.
- `ThermalPolicyTests`: state transitions map to every-frame / every-second-frame / paused.
- `FrameRenderingTests`: offscreen renderer output on fixture textures (Spotlight colour map, Map edges) matches references within tolerance.

## 4. Unit test inventory (ml)

- `test_backbone.py`: truncation at layer 10 returns [B, 261, 384]; the fixed stem equals `prepare_tokens_with_masks` elementwise (CLS, registers without position embedding, then patches); truncated + tail equals the hub classifier with `layers=1`.
- `test_stream.py`: deterministic sampling with a fixed seed; buffer never yields a token twice in one fill cycle; normalisation statistics on synthetic data (mean norm `sqrt(384)`).
- `test_sae.py`: shapes; BatchTopK keeps exactly B*k entries; decoder rows unit norm after a step; Matryoshka prefix decode; inference threshold yields L0 near k on held-out synthetic data; EV >= 0.9 on synthetic sparse data within 60 s CPU.
- `test_train.py`: a saved model checkpoint reloads with identical encode/decode outputs; metrics lines are well formed.
- `test_eval.py`: EV, L0, per-group active counts, slot overflow share and classifier agreement on synthetic data with known answers.
- `test_stats.py`, `test_crops.py`: top-example heap keeps one patch per image; crop window clamps at borders; thumbnail size 80x80; grid numbering matches the shuffle order in a 4x4 scoring grid.
- `test_label.py`: prompt rendering, strict JSON parsing, retry path, balanced accuracy maths on the 1/32 grid, hard-negative sampling from the same group (with a fake VLM).
- `test_causal.py`: control matching on mass and active patches; random-direction fallback length and determinism; metrics computed on a synthetic tail.
- `test_zoom.py`: the Python rail rule matches the Swift spec on a scripted frame (reserved slots, Map dominance).
- `test_bundle.py`: schema validation (incl. `thumbTiers`, `interim`), per-tier thumbnail counts, size ceiling ladder, `decoder.f16` layout and `W_dec / c` scaling, `classes.json` generated from the pinned mapping.
- `test_synsets.py`: `imagenet_synsets.tsv` has 1000 lines, wnids sorted, index 0 `n01440764` and 999 `n15075141`, names match torchvision's bundled ImageNet categories (case and punctuation normalised), file SHA-256 equals the recorded value.
- `test_named_top1.py`: tail top-1 name on each committed owner fixture equals `expected.tsv`; skipped with "no labelled owner fixtures yet (ADR-040)" while the folder is empty.
- `test_contract.py`, `test_parity.py`: section 2; plus the compute-plan rules (no int concat, encoder >= 95% ANE-preferred ops, top-k never on GPU), `featureSum`/`featureCount` against PyTorch, and the stub's fixture frame and expected residual rows written consistently.
- `test_cli_help.py`: every command and flag in the `ml/README.md` runbook exists in `--help` output.

## 5. On-device script (owner, after each install)

Kept short and numbered in each plan's report; the template:
1. Open LiveScope, press Start microscope, allow the camera. Expected: live view with the HUD within 15 s on first launch (ANE compile), 3 s afterwards. Send: the first-launch wait in seconds.
2. Put the phone on a stand facing a desk for 60 s. Send: a screenshot of the HUD (fps, p50, p95, thermal; debug counters for Jaccard and rail changes from w2).
3. (w2+) Tap an object. Expected: frame freezes, inspector lists features with labels. Send: screenshot.
4. (w2+) Start iOS screen recording, repeat step 2 for 30 s. Send: whether fps dropped and by how much.
5. (w3) Freeze on a demo object, open a feature, press Ablate. Expected: three rows, control row filled. Then Go live. Send: screenshots of both.
6. Feel check, one line each: is the rail readable at arm's length; is the overlay too strong or too weak; are taps comfortable.
