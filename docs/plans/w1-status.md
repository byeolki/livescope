# Week 1 status

- Date: 2026-11-28 (conductor)
- Base: `main` at e42364b; worker branches are local, not pushed, not merged.
- Scope of this pass: every week-1 task that needs neither the owner nor a GPU rental.

## livescope-ml (`work/ml`, report a380559: `docs/plans/livescope-w1-ml.report.md`)

| Task | Status | Commits | Tests |
|-|-|-|-|
| T1 scaffold | done | 8005550 | `pytest` |
| T2 backbone, stem, tail | done | 39c69d3 | `test_backbone` (stem diff 0.0 at 224 and 196; tail within 1e-4 for L = 9, 10, 11) |
| T3 SAE module | done | 51c4b4c | `test_sae` |
| T4 export + stub + synsets | done | 5c1aa47 | `test_contract`, `test_synsets`; stub at `artifacts/stub/` (80.6 MiB, sae_id 4d22b7d5c7b5) and `stub-196/` |
| T5 streaming, extract | done | e370500, 4c0d6e3, 874db4d | `test_stream` |
| T6 training | done | d6520c0 | `test_train` (CPU smoke EV >= 0.9) |
| T7 evaluation | done | eb1dd48, d23c990 | `test_eval` |
| T8 parity | done | c2fd8e5, 4c0d6e3 | `test_parity`: patch cosine 0.99987 (min 0.9961), top-10 overlap 0.953, tail 24/24; encoder 99.3% ANE |
| T9a Open Images listing, stats, crops, review sheet, interim bundle | done | 741a9c0, cb51395 | `test_openimages`, `test_stats`, `test_crops`, `test_bundle`; interim stub catalog at `artifacts/stub/FeatureCatalog-interim/` |
| T9b causal, zoom-check, demo-image | done | 2ab8413 | `test_causal`, `test_zoom` |
| T10 R1 runbook | done | e4a1063 | `test_cli_help` |
| T11 rental R1 + Mac post-processing | done 2026-11-29 in one R1+R2 rental (instance 63039299, destroyed; $2.126; credit $6.159) | 1ed7b3d .. 58e8f49 on `work/ml` | report `docs/plans/livescope-r1.report.md` (on `work/ml`): SC3/SC4/SC12 pass both layers, SC9 fails, SC13 below target |

Suite re-run by the conductor: `cd ml && uv run pytest -q` -> 87 passed, 2 skipped (named top-1, "no labelled owner fixtures yet (ADR-040)").

## livescope-app (`work/app`, report 40f6359: `docs/plans/livescope-w1-app.report.md`)

| Task | Status | Commits | Tests |
|-|-|-|-|
| T1 scaffold, host-less tests, iOS and Mac targets | done | bcb0a74 | package tests build on macOS and the iOS Simulator |
| T2 core types | done | 57c05cc | PatchGrid, FeatureFrame, FeatureColumn, LatencyStats tests |
| T3 artefacts and test wiring | done | b0dfd06 | `ModelContractTests` on the stub; `check-app-bundle.sh` passes for iOS and Mac |
| T4 capture + preprocessing | done | c90911b, 731397f | fixture residual cosine >= 0.99 on every row (worst 0.9918 Mac, 0.9910 simulator); swapped channels fail (0.73) |
| T5 engine + HUD | done | 06fa22e | frame-drop and thermal policy tests |
| T6 rendering (live + offscreen) | done | 3e33463, c523f04 | `FrameRenderingTests`; Spotlight snapshot |
| T7 visual direction | done; owner approved A "Instrument" on 2026-11-29 (ADR-043) | e806054 (history rewritten with JPEG stills), 17125f2 (B removed from the tree), 03a9af4 (B mock code removed), 845f165 (stills writer saves JPEG) | 16 stills via `ImageRenderer`, no app launched |
| T8 S1 states, snapshots, staged SC10 allowlist | done | 4dd44cb | 12 references; coverage test passes with the staged allowlist; headless simulator screenshot |
| T9 device and Mac check scripts | done; running them is an owner action | 238976f | - |

Suites: iOS Simulator `xcodebuild test` 66 + 6 tests passed (worker run); macOS `swift test` 66 tests passed (re-run by the conductor).

## Conductor decisions from the reports

1. `Preprocessor` uses high-quality (Lanczos5) resampling; 05 section 2 updated on main.
2. Mac shows every camera mirrored in w1 (no position on macOS); revisit if the owner uses an iPhone as webcam.
3. The temporary start panel (`awaitingStart`) stays until S0 lands in w2.
4. The visual-direction PNGs are re-encoded to JPEG in the local `work/app` history (visual-direction stills 13 MB -> 1.7 MB, shots folder 21 MB -> 9.9 MB, branch blobs 24.0 MB -> 15.8 MB; no PNG of the proposals remains in the branch history), B is removed from the tree and from the mock code (kept only in history), and the stills writer now saves JPEG, per the owner on 2026-11-29. `swift test`: 66 + 7 tests pass.
5. `.gitignore`: `data/` scoped to the repo root (e42364b) so `ml/src/livescope_ml/data/` is tracked.

## Pending owner actions

1. Create `app/Config/Signing.local.xcconfig` with `DEVELOPMENT_TEAM` (copy the `.example`).
2. 12/2: install the stub build (`scripts/install-device.sh --stub`), send the HUD screenshot (SC1, gates R1; `stub-196` is ready if it fails).
3. 12/2: 6-12 rough demo-scene photos, with the expected ImageNet class for 3-4 of them (ADR-037, ADR-040).
4. Approve rental R1 (<= 5 h, <= $6) after the 12/2 result.
5. 12/5: real-model device check, Mac webcam check (`scripts/build-mac.sh`, open the app), unlabelled review sheets (~30 min).
6. Approve merging `work/ml` and `work/app` into `main` (the conductor merges and pushes only after this).

## Not run

- No GPU rental, no dataset download, no device or Mac app launch by any agent.
- CUDA code paths (bf16 autocast, GPU shuffle buffer, CUDA BatchTopK) have not run anywhere; R1's first-minutes probe covers them.
