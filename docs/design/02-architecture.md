# 02 Architecture and module boundaries

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)).

## 1. System overview

```mermaid
flowchart LR
  subgraph Offline["Offline (ml/, Mac + one rented RTX 5090)"]
    DS[(COCO 2017 train + unlabeled)] --> EXT[stream extractor\nDINOv2-S/14-reg, layer 10]
    EXT --> BUF[GPU shuffle buffer]
    BUF --> TR[Matryoshka BatchTopK SAE trainer]
    TR --> CK[(checkpoint\nsafetensors + config)]
    OI[(Open Images V7 val\nCC BY 2.0)] --> ST
    CK --> ST[feature stats + top examples]
    ST --> CR[crops + thumbnails]
    CR --> LB[VLM labeler\n+ held-out detection scoring]
    LB --> RV[owner review\n50 random + 30 demo]
    CK --> EXP[Core ML export\nencoder + top-k + tail]
    RV --> BUN[catalog bundle writer]
    CR --> BUN
    CK --> BUN
  end
  subgraph Artifacts["Release artifacts (not in git)"]
    H[LiveScopeEncoder.mlpackage\nLiveScopeTopK.mlpackage]
    T[LiveScopeTail.mlpackage]
    C[FeatureCatalog/\ncatalog.json, thumbs.bin,\ndecoder.f16, classes.json,\nattributions.json]
  end
  EXP --> H & T
  BUN --> C
  subgraph App["app/ (iOS + macOS)"]
    CAM[CaptureSource\ncamera or sample photo] --> PRE[Preprocessor\ncrop + scale 224]
    PRE --> ENG[FeatureEngine actor\nencoder ANE + top-k CPU]
    ENG --> STAB[FeatureStabilizer\nEMA + hysteresis]
    ENG --> CAU[CausalEngine actor\nablate + tail model]
    STAB --> VM[LiveViewModel\nMainActor]
    CAU --> VM
    VM --> UI[SwiftUI screens]
    VM --> MTL[Metal renderer\nframe + heatmap]
  end
  H --> ENG
  T --> CAU
  C --> VM & CAU
```

The only coupling between `ml/` and `app/` is the model contract and the catalog format in [04-model-contract.md](04-model-contract.md). Both sides test against that document, and the contract has a version number checked at load time.

## 2. Repository layout

```
livescope/
  README.md, CLAUDE.md, .gitignore          conductor-owned, changed on main
  docs/design/                              conductor-owned
  docs/plans/, docs/research/               plans by conductor, reports by the worker that ran them
  ml/                                       livescope-ml
    pyproject.toml, uv.lock
    src/livescope_ml/...
    tests/
    review/                                 small CSVs from the owner's hand checks (committed)
    README.md                               vast.ai runbook
  app/                                      livescope-app
    project.yml                             xcodegen
    Packages/LiveScopeKit/                  local Swift package (shared core + UI)
    iOS/, macOS/                            thin app targets
    scripts/fetch-artifacts.sh              copies a built artifact set into the app bundle resources
    Fixtures/                               tiny contract fixtures (stub model, 8-feature catalog) used by tests
```

Large artifacts live outside git: `ml/.cache/` (weights), `ml/runs/<run-id>/` (checkpoints, stats), `artifacts/<sae-id>/` (release set). All are in `.gitignore`. Release artifact sets are uploaded as a GitHub Release asset only with the owner's approval (publishing is on the escalate list).

## 3. `ml/` package `livescope_ml`

Python 3.12, uv, PyTorch, coremltools. One CLI entry point `livescope` with subcommands. Each module has one job.

| Module | Responsibility | Depends on |
|-|-|-|
| `config.py` | Typed run configs (dataclasses), load/save JSON, validation at the boundary | - |
| `data/coco.py` | COCO 2017 train + unlabeled image listing for training activations | config |
| `data/openimages.py` | Open Images V7 validation listing with per-image licence, author, original URL (example crops) | config |
| `data/loader.py` | Image decode, augmentation views (random resized crop, flip), deterministic seeding, worker processes | coco |
| `backbone.py` | Load DINOv2-S/14-reg, freeze, fixed-size position embedding, truncate at layer L, return tokens split into CLS / registers / patches | torch hub weights |
| `stream.py` | Streaming activation producer: loader -> backbone -> patch sampler -> GPU shuffle buffer -> batches; normalisation statistics | backbone, loader |
| `extract.py` | Offline extraction to sharded fp16 `.npy` (used for the fixed eval set and for tests, not for the main training run) | stream |
| `sae.py` | `MatryoshkaBatchTopKSAE` module: encode, decode, prefix decode, inference threshold, decoder norm projection | torch |
| `train.py` | Training loop, losses, aux-k, dead tracking, LR schedule, checkpointing, resumption | sae, stream |
| `evaluate.py` | Explained variance, L0, dead fraction, per-group stats, classifier-agreement metric | sae, backbone |
| `stats.py` | Feature statistics and top-example index over an example image set | sae, backbone, openimages |
| `crops.py` | Crop windows around patches, render VLM grids and app thumbnails | stats |
| `label/vlm.py` | VLM prompting via vLLM offline batch API, JSON parsing, retries | crops |
| `label/score.py` | Held-out detection scoring with the same VLM, confidence, dense flags | crops, label/vlm |
| `review.py` | Static HTML contact sheets for owner review and CSV import | crops |
| `causal.py` | Offline causal evaluation (ablate vs matched random, SC9) | sae, backbone |
| `export/coreml.py` | Build encoder, top-k and tail torch modules, convert, set metadata, check compute plans | backbone, sae |
| `export/parity.py` | PyTorch vs Core ML parity checks | export |
| `bundle.py` | Write the catalog bundle (catalog.json, thumbs.bin, decoder.f16, classes, attributions), validate size budget | stats, label, sae |
| `cli.py` | Subcommands: `extract`, `train`, `eval`, `stats`, `crops`, `label`, `score`, `review`, `causal`, `export`, `bundle`, `demo-image` | all |

Rules: no module imports `cli`; I/O stays in `cli`, `data`, `bundle`, `export` and `checkpoint` helpers; `sae.py`, the metrics in `evaluate.py` and the scoring maths in `label/score.py` are pure and unit-tested on CPU.

## 4. `app/` targets and packages

Swift 6 language mode, strict concurrency, iOS 17.0+ and macOS 14.0+ (ADR-011). xcodegen `project.yml` defines:

| Target | Kind | Contents |
|-|-|-|
| `LiveScopeKit` (local SwiftPM package, products below) | library | everything shared |
| `LiveScope` | iOS app | `@main` App, Info.plist (camera usage string), asset catalog, bundles artifacts |
| `LiveScopeMac` | macOS app | `@main` App, window scene, Settings scene, camera entitlement, sandbox |
| `LiveScopeKitTests` | unit test bundle (runs on macOS and iOS simulator) | Swift Testing tests for core |
| `LiveScopeSnapshotTests` | iOS simulator test bundle | screen-state snapshots, light and dark |

`LiveScopeKit` products and modules:

| Module | Responsibility | Imports |
|-|-|-|
| `LiveScopeCore` | Pure value types and algorithms: `FeatureFrame` (decoded top-k), `PatchGrid` geometry and hit testing, `FeatureStabilizer`, `LatencyStats`, `FeatureCatalog` model and decoding, `Ablation` (residual edit maths), `LevelFilter`. No AVFoundation, no Core ML, no UI. | Foundation |
| `LiveScopeEngine` | Core ML and capture: `ModelContract` validation, `FeatureEngine` actor (encoder + top-k), `CausalEngine` actor (tail), `Preprocessor` (vImage crop and scale into pooled pixel buffers), `CaptureSource` protocol with `CameraSource` and `SamplePhotoSource`, `ThermalMonitor`. | LiveScopeCore, CoreML, AVFoundation, Accelerate, CoreVideo |
| `LiveScopeRender` | Metal: `FrameRenderer` (camera texture via `CVMetalTextureCache`, heatmap and map overlays, colour maps), shaders. | LiveScopeCore, Metal, MetalKit |
| `LiveScopeUI` | SwiftUI screens S0-S6, view models (`LiveViewModel` on `@MainActor`), design tokens, `MTKView` wrapper for iOS and macOS. | all of the above, SwiftUI |

Dependency direction is strictly Core <- Engine <- Render <- UI; Core has no platform imports so it is fully unit-testable. No third-party packages (ADR-013); the snapshot helper is in-house (`ImageRenderer` to PNG, per-pixel tolerance compare).

## 5. Ownership

| Path | Owner session |
|-|-|
| `ml/**`, `docs/research/spike-*.md` written by ml spikes | livescope-ml |
| `app/**` | livescope-app |
| `docs/design/**`, `docs/plans/*.md` (plans), `README.md`, `CLAUDE.md`, `.gitignore` | conductor |
| `docs/plans/*.report.md` | the worker that ran the plan |

Cross-area changes go through the conductor: a worker that needs a contract change writes it in its report's Open questions; the conductor updates [04-model-contract.md](04-model-contract.md) and bumps the contract version on main, then both workers rebase.
