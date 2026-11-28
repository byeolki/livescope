# 11 Decision log

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). ADR style: each decision has a date, status, the decision, the reason and the rejected options. Reversals are struck through with the date, never deleted. "Tentative" means decided for now by the conductor and open to the independent review; "accepted" means confirmed by the owner.

### ADR-001 Backbone: DINOv2 ViT-S/14 with registers at 224
- 2026-11-28, tentative.
- Decision: `dinov2_vits14_reg`, 224x224 input, 256 patch tokens.
- Reason: strongest patch-level features among small ViTs, uniform patch tokens (needed for per-patch SAE), Apache-2.0, and Apple ships a Core ML model built on DINOv2-S (Depth Anything V2 Small, 24.8M parameters, 31-34 ms on iPhone 12/15 Pro Max ANE at 518x396, https://huggingface.co/apple/coreml-depth-anything-v2-small); at 224 we process ~4.6x fewer tokens.
- Rejected: MobileCLIP/FastViT (hybrid conv, no uniform patch tokens; research-only weights), CLIP B/16 (noisy patch maps, 4x the FLOPs), SigLIP (too heavy). 308 input: kept as a latency experiment only.

### ADR-002 SAE: Matryoshka BatchTopK, 384 -> 8,192, k = 32, groups 512/2,048/8,192
- 2026-11-28, tentative.
- Reason: BatchTopK fixes average sparsity without an L1 coefficient sweep (https://arxiv.org/html/2412.06410); Matryoshka prefixes give the zoom feature for free and reduce feature absorption (https://arxiv.org/html/2503.17547). 8,192 (21x) keeps the encoder at 3.1M parameters, cheap on device.
- Rejected: ReLU + L1 as in saev (L0 ~729 on DINOv2-B, too dense to show, https://arxiv.org/html/2502.06755v2); 16k-32k dictionaries (larger catalog and encoder, more dead features with our token budget); separate SAEs per level (zoom would not be one model).

### ADR-003 Read point: output of block 10 of 12
- 2026-11-28, tentative. Reason and fallback in [03-ml-pipeline.md](03-ml-pipeline.md) section 1. Rejected: layer 12 (no downstream blocks for the causal demo), layer 11 (one block downstream; kept as fallback R5), multiple layers (cut).

### ADR-004 Datasets: COCO 2017 for training, Open Images V7 val for crops
- 2026-11-28, tentative. Reason and rejected options in [03-ml-pipeline.md](03-ml-pipeline.md) section 2. ~~ImageNet-1k for training (11/28 design v0.1)~~ replaced 2026-11-28: gated, non-commercial research terms silent on derived artefacts, object-centred domain.

### ADR-005 Stream activations on the GPU instead of storing them
- 2026-11-28, tentative. Reason: 200M tokens would need ~150 GB on disk; extraction costs about as much as the SAE step (spike B). A fixed 512k-token eval set is stored for reproducible metrics.

### ADR-006 Token budget 200M
- 2026-11-28, tentative. Reason: 2x the only documented DINOv2 SAE budget (~100M, saev); fits the 8 h gate per spike B. Revisit after R1 metrics.

### ADR-007 Causal readout: DINOv2's own ImageNet linear head after the remaining blocks
- 2026-11-28, tentative. Reason: the readout must be computation we did not fit to our features; see [06-causal-demo.md](06-causal-demo.md).

### ADR-008 Label scoring with the same VLM (held-out detection), no MobileCLIP
- 2026-11-28, tentative. Reason: MobileCLIP weights are under Apple's research-only model terms (https://raw.githubusercontent.com/apple/ml-mobileclip/main/LICENSE_MODELS), and detection on held-out crops tests the label directly rather than an embedding similarity. ~~MobileCLIP cross-scoring (design v0.1)~~ replaced 2026-11-28.

### ADR-009 Stabilisation: time-based EMA + rail hysteresis with presets
- 2026-11-28, tentative. Parameters in [05-app-runtime.md](05-app-runtime.md) section 5; tuned in w3-app against SC7/SC8.

### ADR-010 Linear head with layers = 1
- 2026-11-28, tentative. Reason: input is concat(CLS, mean patch) of the final layer only, so the tail needs just the residual; the 4-layer head also reads block 8 and 9 CLS tokens (https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py).

### ADR-011 Minimum OS: iOS 17 / macOS 14
- 2026-11-28, tentative. Reason: `videoRotationAngle`, async Core ML prediction, Swift 6 toolchain; the owner's iPhone 16 Pro runs a current iOS anyway. Raise to iOS 18 / macOS 15 only if spike A shows the iOS 18 target is measurably faster (e.g. SDPA op), since that limits nobody who matters for the demo.

### ADR-012 English-only UI
- 2026-11-28, tentative. Reason: international judges; one language halves copy and snapshot work.

### ADR-013 No third-party Swift packages
- 2026-11-28, tentative. Reason: new dependencies are on the escalate list, and everything needed (camera, Core ML, Metal, Accelerate, snapshot via `ImageRenderer`) is in the SDK.

### ADR-014 Per-group top-k slots 8/8/16 in the head
- 2026-11-28, tentative. Reason: the level filter becomes a slot range with no re-ranking, and coarse features cannot be crowded out of the output by fine ones; spike A measures the latency cost against a single top-32.

### ADR-015 Draw the analysed frame in Metal rather than use a preview layer
- 2026-11-28, tentative. Reason: the overlay always matches the pixels it describes; costs display latency equal to inference time ([05-app-runtime.md](05-app-runtime.md) section 4).

### ADR-016 Inspector freezes the frame
- 2026-11-28, tentative. Reason: the features listed must be the features of the image on screen; a live list under a moving camera cannot be read.

### ADR-017 Two standing workers by area, conductor owns repo-wide files
- 2026-11-28, accepted (owner, CLAUDE.md d3bacc1).
