# 07 Testing and verification matrix

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). All automated checks are background-safe (headless, no windows, no focus): Python tests via `uv run pytest`, Swift via `xcodebuild test` on the iOS Simulator destination and `swift test` / macOS unit tests, snapshots rendered off-screen with `ImageRenderer`. Nothing in this matrix opens Simulator.app, a browser or a window; on-device checks are done by the owner from a numbered script.

## 1. Test layers

| Layer | Tool | Runs where | Owner |
|-|-|-|-|
| ML unit | pytest, CPU, synthetic data | Mac (worker) | livescope-ml |
| ML parity | pytest + coremltools predict, 4-8 images | Mac (worker) | livescope-ml |
| ML run metrics | `livescope eval`, `stats`, `causal`, `review score` | rented 5090, outputs copied back | livescope-ml (owner approves rental) |
| App unit | Swift Testing in `LiveScopeKitTests` | `xcodebuild test` on iOS Simulator destination + macOS | livescope-app |
| App contract | `ModelContractTests` with stub models | same | livescope-app |
| App snapshot | `LiveScopeSnapshotTests`, light and dark, iPhone 16 Pro size | iOS Simulator destination, headless | livescope-app |
| Simulator screenshot | `xcrun simctl io booted screenshot` of sample-photo mode (no Simulator.app) | headless simulator | livescope-app |
| On device | numbered script, HUD and exported logs | owner's iPhone 16 Pro | owner (needs manual check) |
| Mac app manual | numbered script | owner's Mac | owner (needs manual check) |

## 2. Gate and criterion mapping

| Criterion | Automated check | Manual check | Plan |
|-|-|-|-|
| SC1 encoder + top-k p50 <= 25 ms | Mac latency benchmark per model and compute unit (proxy, reported not gated; spike A baseline 5.5 ms); `LatencyStats` percentile unit test | HUD p50/p95 over 60 s, static scene, phone at room temperature, screenshot sent back | w1-ml, w1-app |
| SC2 loop >= 20 fps | frame-drop policy unit test (engine drops while busy, never queues more than one) | HUD fps over 60 s, live view, Map overlay on | w1-app, w2-app |
| SC3 parity | `test_parity.py`: residual patch cosine mean >= 0.99 (min reported), top-10 overlap >= 80%, tail logits top-1 agreement on 8 images | - | w1-ml |
| SC4 SAE quality | `test_sae.py` on synthetic sparse data (EV >= 0.9 in CPU budget); real run `metrics.json` EV_8192 >= 0.75, dead < 10%, wall time <= 8 h | owner reads metrics summary | w1-ml |
| SC5 meaningful >= 60% | `review score` from CSV | owner fills the 50-row CSV | w2-ml |
| SC6 label accuracy >= 60% | `review score` | same CSV | w2-ml |
| SC7 raw Jaccard >= 0.6 | stabiliser unit test computes Jaccard correctly on a scripted sequence | debug log export on a static scene for 30 s (phone on a stand) | w2-app (log), w3-app (tune) |
| SC8 rail changes <= 1 per 5 s | stabiliser unit tests: scripted noisy sequence keeps the rail fixed under Normal; a sustained new feature enters after `T_enter` | same 30 s static run | w3-app |
| SC9 causal specificity >= 80% | `livescope causal` on 500 images | owner watches S5 on 3 demo scenes | w2-ml, w3-app |
| SC10 every state snapshotted | snapshot test list enumerates every state in [01-product.md](01-product.md) section 7; a test fails if a state has no reference image | owner reviews the snapshot sheet | w2-app, w3-app |
| SC11 app <= 150 MB | `bundle --check` size budget; archive size printed by a script | - | w3-app |

## 3. Unit test inventory (app)

- `PatchGridTests`: centre square for 1280x720 and 720x1280; tap mapping at corners and centre; mirrored mapping on Mac; points outside the square return nil.
- `PreprocessorTests`: a synthetic BGRA buffer with a known pattern crops and scales to the expected 224x224 pixels (tolerance 2/255); pool reuse does not allocate per frame.
- `FeatureFrameTests`: decoding of `indices_g0/1/2` + `values` fixtures with group offsets 0 / 512 / 2048 added, empty (zero-valued) slots ignored, level filter keeps slot ranges 0-7 / 0-15 / 0-31.
- `FeatureStabilizerTests`: time-based alpha at 30 and 15 fps gives the same e after 1 s; hysteresis enter/exit/dwell timings; slot positions stable; dense features excluded; Off preset equals raw top-5.
- `LatencyStatsTests`: p50/p95 on known sequences, ring buffer wrap.
- `AblationTests`: subtracting `a * d_f` on a fixture residual matches a precomputed result; control picker respects the 0.5x-2x mass window and the 2 s hold.
- `CatalogTests`: decode fixture catalog, thumbnail offsets read valid JPEG headers, mismatch produces a reason naming both ids.
- `ModelContractTests`: stub encoder, top-k and tail load with their fixed compute units; input and output names, shapes, dtypes and metadata as in [04-model-contract.md](04-model-contract.md); `z` is handed from encoder to top-k without a Swift copy.
- `ThermalPolicyTests`: state transitions map to every-frame / every-second-frame / paused.

## 4. Unit test inventory (ml)

- `test_backbone.py`: truncation at layer 10 returns [B, 261, 384]; fixed position embedding equals hub interpolation at 224; token split order.
- `test_stream.py`: deterministic sampling with a fixed seed; buffer never yields a token twice in one fill cycle; normalisation statistics on synthetic data.
- `test_sae.py`: shapes; BatchTopK keeps exactly B*k entries; decoder rows unit norm after a step; Matryoshka prefix decode; inference threshold yields L0 near k on held-out synthetic data; EV >= 0.9 on synthetic sparse data within 60 s CPU.
- `test_train.py`: checkpoint, kill, resume gives bit-identical metrics for the next 10 steps on CPU.
- `test_stats.py`, `test_crops.py`: top-example heap keeps one patch per image; crop window clamps at borders; thumbnail size.
- `test_label.py`: prompt rendering, strict JSON parsing, retry path, balanced accuracy maths (with a fake VLM).
- `test_bundle.py`: schema validation, size budget enforcement, `decoder.f16` layout and `W_dec / c` scaling.
- `test_contract.py`, `test_parity.py`: section 2; plus the compute-plan rules (no int concat, encoder >= 95% ANE-preferred ops, top-k never on GPU).
- `test_cli_help.py`: every command and flag in `ml/README.md` runbook exists in `--help` output.

## 5. On-device script (owner, after each w1/w2/w3 install)

Kept short and numbered in each plan's report; the template:
1. Open LiveScope, press Start microscope, allow the camera. Expected: live view with the HUD within 5 s.
2. Put the phone on a stand facing a desk for 60 s. Send: a screenshot of the HUD (fps, p50, p95, thermal).
3. (w2+) Tap the keyboard. Expected: frame freezes, inspector lists features with labels. Send: screenshot.
4. (w2+) Export debug log (Settings > Export log), AirDrop it to the Mac. Used for SC7/SC8.
5. (w3) Open a feature, press Ablate on the keyboard scene. Send: screenshot of the three rows.
