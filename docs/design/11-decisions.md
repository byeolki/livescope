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
- 2026-11-28, tentative. Reason: 200M tokens would need ~150 GB on disk, while the 5090 extracts an estimated 3k-6k images/s (spike B), so recomputing is cheaper than storing; the pace is set by JPEG decoding on >= 16 vCPUs. A fixed 512k-token eval set is stored for reproducible metrics. Spike B's option (a), storing 64 patches per image once for fast reruns, is allowed in the rental's NVMe if a retrain is needed.

### ADR-006 Token budget 200M
- 2026-11-28, tentative. Reason: 2x the only documented DINOv2 SAE budget (~100M, saev). Spike B puts 200M tokens at 11-30 min on a 5090 including slack, so the budget is limited by data diversity, not GPU time; up to 500M is the R4 fallback inside the same rental.

### ADR-007 Causal readout: DINOv2's own ImageNet linear head after the remaining blocks
- 2026-11-28, tentative. Reason: the readout must be computation we did not fit to our features; see [06-causal-demo.md](06-causal-demo.md).

### ADR-008 Label scoring with the same VLM (held-out detection), no MobileCLIP
- 2026-11-28, tentative. Reason: MobileCLIP weights are under Apple's research-only model terms (https://raw.githubusercontent.com/apple/ml-mobileclip/main/LICENSE_MODELS), and detection on held-out crops tests the label directly rather than an embedding similarity. ~~MobileCLIP cross-scoring (design v0.1)~~ replaced 2026-11-28.

### ADR-009 Stabilisation: time-based EMA + rail hysteresis with presets
- 2026-11-28, tentative. Parameters in [05-app-runtime.md](05-app-runtime.md) section 5; tuned in w3-app against SC7/SC8.

### ADR-010 Linear head with layers = 1
- 2026-11-28, tentative. Reason: input is concat(CLS, mean patch) of the final layer only, so the tail needs just the residual; the 4-layer head also reads block 8 and 9 CLS tokens (https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py).

### ADR-011 Minimum OS: iOS 17 / macOS 14
- 2026-11-28, tentative. Reason: `videoRotationAngle`, async Core ML prediction, Swift 6 toolchain. Spike A: the iOS 18 target (fused attention op) made the tail ~10% faster (1.68 -> 1.52 ms) and left the encoder unchanged, so it is not worth raising the minimum OS.

### ADR-012 English-only UI
- 2026-11-28, tentative. Reason: international judges; one language halves copy and snapshot work.

### ADR-013 No third-party Swift packages
- 2026-11-28, tentative. Reason: new dependencies are on the escalate list, and everything needed (camera, Core ML, Metal, Accelerate, snapshot via `ImageRenderer`) is in the SDK.

### ADR-014 Per-group top-k slots 8/8/16
- 2026-11-28, tentative. Reason: the level filter becomes a slot range with no re-ranking, and coarse features cannot be crowded out of the output by fine ones. Spike A: free in the split layout (CPU top-k 1.15 ms either way); on the ANE it would have cost +0.4 to +2.4 ms. Ids are emitted group-local per group (`indices_g0/1/2`) because an int concat in-graph moves the whole model off the ANE.

### ADR-015 Draw the analysed frame in Metal rather than use a preview layer
- 2026-11-28, tentative. Reason: the overlay always matches the pixels it describes; costs display latency equal to inference time ([05-app-runtime.md](05-app-runtime.md) section 4).

### ADR-016 Inspector freezes the frame
- 2026-11-28, tentative. Reason: the features listed must be the features of the image on screen; a live list under a moving camera cannot be read.

### ADR-017 Two standing workers by area, conductor owns repo-wide files
- 2026-11-28, accepted (owner, CLAUDE.md d3bacc1).

### ADR-018 Split the head: ANE encoder + CPU top-k model
- 2026-11-28, tentative, from spike A. ~~One fused Core ML package with in-graph top-k (design v0.1)~~ replaced 2026-11-28.
- Decision: `LiveScopeEncoder` (backbone to block 10 + SAE encoder, outputs `z`, `featureMax`, `residual`) on the ANE, then `LiveScopeTopK` (grouped top-k) on the CPU.
- Reason: measured on the M4 Pro ANE, the fused head took 16.5 ms p50, of which top-k and the int32 index outputs took ~13 ms; the split pair took 5.5 ms p50 with identical outputs. The "too large per frame" worry about `z` (4 MB) applies to copying it into Swift, not to handing it between two Core ML models (~1 ms in spike A).
- Rejected: fp16 feature ids (inexact above 2048); in-graph int concat (whole model leaves the ANE); Swift top-k (numpy reference 5.4 ms; kept as the R2 fallback).

### ADR-019 Fixed compute units per model; no GPU for top-k
- 2026-11-28, tentative, from spike A. Encoder and tail `.cpuAndNeuralEngine`, top-k `.cpuOnly`. Reason: on `.cpuAndGPU` a fused top-32 returned wrong top-k (overlap 0.51), and GPU timings swung 2-3x while the GPU was shared with the display.

### ADR-020 Train a layer-11 SAE in R1 as a spare
- 2026-11-28, tentative, from spike B. Reason: 200M tokens of SAE training is minutes of GPU time (11-30 min with a 3-5x slack factor), so a second SAE at layer 11 costs well under an hour of R1 and removes the R3 rental from the R5 fallback path. Layer 11 adds no device latency worth noting (spike A: ~0.3 ms per block).
