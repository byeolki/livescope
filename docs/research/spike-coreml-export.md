# Spike A: fused Core ML export (DINOv2-S/14-reg + SAE encoder + in-graph top-k)

- Date: 2026-11-28. Worker: livescope ml worker. Throwaway code: `/tmp/livescope-spikes/a/` (not in git).
- Bottom line: every op converts and parity passes easily. The fused single-model design is **not** the fastest on the ANE (Apple Neural Engine) at all: top-k and its int32 index outputs take more ANE time than the whole backbone. Recommended layout: **ANE model (backbone + SAE encoder → `z`, `featureMax`, `residual`) + a tiny CPU top-k model (or Swift/Accelerate top-k)**. On this M4 Pro that runs end to end in 5.5 ms, against 16.5 ms for the fused model on the ANE.

## Goal
Check that the LiveScope head (backbone to layer L + SAE encoder + top-k) and tail (layers L..11 + ImageNet linear readout) convert to Core ML mlprogram fp16 with every op in-graph, match PyTorch, and run fast enough. Also find what stops them from running on the ANE.

## Setup
- Hardware: MacBook Pro M4 Pro (12 CPU cores, 24 GB), macOS 27.0.1 (26A434). Python predict() from coremltools, all runs under `nice -n 10`, headless.
- Software: Python 3.12.11 (uv venv), torch 2.7.0, torchvision 0.22.0, coremltools 9.0, numpy 2.3.5. torch 2.15 was installed first, but coremltools 9.0 warns that 2.7.0 is the newest torch it has been tested with ([releases](https://github.com/apple/coremltools/releases)), so the venv was pinned to 2.7.0.
- Backbone: `torch.hub.load("facebookresearch/dinov2", "dinov2_vits14_reg_lc", layers=1)`. torch.hub was chosen over HF `facebook/dinov2-with-registers-small` because the official ImageNet linear heads are published only through the hub `_lc` entry points ([classifiers.py](https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py)). Using the hub also means the backbone and head modules come from one codebase, and the tail reuses those exact modules.
  - Backbone weights: `https://dl.fbaipublicfiles.com/dinov2/dinov2_vits14/dinov2_vits14_reg4_pretrain.pth` (84.2 MB).
  - Linear head weights (1 layer, used): `https://dl.fbaipublicfiles.com/dinov2/dinov2_vits14/dinov2_vits14_reg4_linear_head.pth` (3.1 MB). The default 4-layer head `..._reg4_linear4_head.pth` (7.3 MB) was also downloaded by the first default call and not used.
- Linear head input, confirmed from the source: `layers=1` → `cat(x_norm_clstoken, x_norm_patchtokens.mean(1))`, 768 → 1000, after the final norm. Register tokens are excluded from the mean. The default `layers=4` head takes CLS from the last 4 blocks (8..11) plus the mean patch of the last block (1920 inputs) ([classifiers.py](https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py)). With L=10 that would need block 8/9 CLS tokens from the head, so the 1-layer head is the natural fit.

## Method
- **Stem** (`common.py`): patch embed → prepend CLS → add a position embedding precomputed with the model's own `interpolate_pos_encoding` for 224 (or 308) → insert 4 registers after CLS. No interpolate op remains. Max abs diff vs `prepare_tokens_with_masks` is 0.0, and tail(head(x)) vs the hub classifier is also 0.0 in fp32.
- **Normalization in-graph**: ImageType RGB with `scale=1/255`, then `(x - mean) / std` as graph constants. Checked whether ImageType could do it instead: the docs say scale is applied first, then a per-channel bias ([image inputs](https://apple.github.io/coremltools/docs-guides/source/image-inputs.html), [input_types](https://apple.github.io/coremltools/source/coremltools.converters.mil.input_types.html)). The docstring says `scale: float or list of floats`, but in coremltools 9.0 a per-channel scale list fails conversion (`insert_image_preprocessing_ops`: "Incompatible dim 3 in shapes (1, 3, 4, 4) vs. (1, 1, 1, 3)", `scale_test.py`). So per-channel std must be in-graph, or folded into the patch-embed conv weights (free; not tried).
- **Head** `LiveScopeHead`: blocks 0..L-1 (L=10 → output of 0-based block 9), SAE on the 256 patch tokens: `z = ReLU((x - b_dec) W_enc + b_enc)`, then `z * (z > θ)` with one global θ. The SAE is randomly initialized (tied, unit-norm rows). θ = 1.785 was calibrated as the (1 - 32/8192) quantile of pre-activations over the 8 test images. Outputs: indices, `values` [1,256,32] fp16, `featureMax` [1,8192] (max over patches), `residual` [1,261,384] (all tokens at layer L, before final norm).
  - Per-group top-k (conductor addendum): group 0 = 0..511 top-8, group 1 = 512..2047 top-8, group 2 = 2048..8191 top-16. Also a single top-32 variant (`head_L10_top32`).
- **Tail** `LiveScopeTail`: input `residual` [B,261,384] fp16 → blocks 10, 11 → final norm → cat(CLS, mean of patch tokens) → linear → `logits` [B,1000]. Built for B=3 (original / ablated / control rows) and B=1.
- Conversion: `ct.convert(torch.jit.trace(...), convert_to="mlprogram", compute_precision=FLOAT16, minimum_deployment_target=iOS17 / iOS18)`.
- ANE eligibility: `coremltools.models.compute_plan.MLComputePlan` loads fine from Python in ct 9.0. It is run on the compiled model with `compute_units=ALL`, which gives the preferred and supported devices per op. No Swift script was needed.
- Parity (`parity.py`): 8 images (gradient, checkerboard, rings, smooth blobs + 4 uniform noise), uint8-quantized like the PIL input. Reference is PyTorch fp32 on CPU. Run on all 4 compute units, both targets.
- Latency (`bench.py`, `ablate2.py`, `split.py`): 10 warmup + 100 timed `predict()` calls, p50/p95. Python overhead was measured with a no-op image-in model: **0.08 ms p50**, negligible. Input PIL images and arrays are built outside the timed loop.

## Results

### Conversion
| Model | iOS17 | iOS18 | topk in-graph | mlpackage |
|---|---|---|---|---|
| head_L9 / L10 / L11 (grouped) | ok | ok | yes (3× topk) | 37 / 41 / 44 MB |
| head_L10_top32 | ok | ok | yes (1× topk) | 41 MB |
| head_L10_308 (22×22 patches) | ok | ok | yes | 41 MB |
| tail_L10_b1 / b3 | ok | ok | n/a | 8.3 MB |

- Every op converts: conv, layer_norm, gelu, softmax/matmul (iOS17) or fused `scaled_dot_product_attention` (iOS18, 10 SDPA ops instead of 20 matmul + 10 softmax), relu, greater, topk, reduce_max, int32 cast.
- Warnings: only the NumPy scalar-conversion deprecation warning and "Tuple detected at graph output", plus the torch-version warning noted above. No op fallbacks.
- int32 outputs work: topk indices come out as int32. Under fp16 precision ct casts them on the **CPU** (`cast` is not ANE-eligible).

### ANE eligibility (MLComputePlan, compute units ALL)
| Model | ops on ANE | ops not ANE-eligible |
|---|---|---|
| head_L10 grouped, **int indices concatenated in-graph (as requested)** | **0 / 282: the whole model goes to GPU** | every op |
| head_L10 grouped, separate `indices_g0/1/2` outputs (fix) | 274 / 279 | 1 `mul` (ImageType 1/255 preprocessing) + 4 `cast` (int32 outputs) |
| head_L10_top32 | 268 / 271 | 1 `mul` + 2 `cast` |
| tail_L10_b1 / b3 | 56 / 56 (iOS17), 50 / 50 (iOS18) | none |

- **Concatenating int index tensors in-graph makes the ANE compiler reject the entire model**, not just that op. `exp_group.py` isolated it on an SAE+topk-only graph: `grouped_offset` (add + concat int) and `grouped_local` (concat int, no add) both give 0/18 on ANE. `grouped_split` (separate int outputs) gives 11/14, and `grouped_values_only` gives 12/12. So the head emits `indices_g0` [1,256,8], `indices_g1` [1,256,8], `indices_g2` [1,256,16] as **group-local** int32. The app adds offsets 0 / 512 / 2048 (256×32 adds per frame) and concatenates.
- A float-index workaround (add the offset in float, concat, output fp16) runs 100% on ANE but is **wrong**: fp16 is exact only for integers ≤ 2048, while group 2 ids run up to 8191. Rejected.

### Parity vs PyTorch fp32 (head_L10 grouped, 8 images; iOS17 / iOS18)
| Compute unit | patch cos mean | patch cos min | top-10 overlap mean | top-32 set overlap | tail logit cos (24 rows) | tail top-1 (24 rows) | e2e top-1 (8) |
|---|---|---|---|---|---|---|---|
| CPU_ONLY | 0.9995 / 0.9995 | 0.9906 / 0.9918 | 0.943 / 0.942 | 0.938 / 0.937 | 0.99984 | 24/24 | 8/8 |
| CPU_AND_GPU | 1.0000 / 1.0000 | 0.9995 / 0.9995 | 0.990 / 0.990 | 0.989 / 0.989 | 1.00000 | 24/24 | 8/8 |
| CPU_AND_NE | 0.9999 / 0.9999 | 0.9961 / 0.9947 | 0.972 / 0.972 | 0.969 / 0.969 | 0.99999 | 24/24 | 7/8 |
| ALL | 0.9999 / 0.9999 | 0.9961 / 0.9947 | 0.972 / 0.972 | 0.969 / 0.969 | 0.99999 | 24/24 | 7/8 |

- Gates (patch cos ≥ 0.99, top-10 overlap ≥ 80%) pass on every unit and both targets.
- The one e2e top-1 miss is noise3: the fp32 top-1 vs top-2 probabilities are 0.076 vs 0.072, a near-tie flipped by fp16. Not a bug.
- `featureMax` max abs error is about 1.8, which equals θ. A latent that sits right at the threshold flips between 0 and about θ. The same flips account for the 3-6% top-k mismatch. With a trained SAE the value distribution near θ is likely sparser, but that is untested.
- The tail rows were (original, ablated = top feature's decoder direction × its activation subtracted from patch tokens, control = random unit direction with the same coefficients). All 24 rows agree on top-1.
- Active slots: about 18 of 32 slots have value > 0 per patch at this θ. The app must ignore zero-valued slots (topk returns arbitrary indices for zeros).

**GPU bug in the fused top32 head:** on CPU_AND_GPU, `head_L10_top32` returns **unsorted, partly wrong** top-k (top-10 overlap 0.50-0.52, 5.7 positives per patch vs 10.4 on CPU). Residuals are correct (cos 1.0000). A standalone topk-only graph is correct on GPU for every width/k tried (8192/32, 8192/16, 6144/16, 4096/32, 2048/32, 1536/8; `gpu_topk.py`). So the problem shows up only when topk follows the fused linear/relu/mask on GPU. The grouped head is correct on GPU (0.990). The ANE and CPU are correct for both.

### Mac latency, M4 Pro (p50 / p95 ms; 100 runs after 10 warmup)
| Model | CPU_ONLY | CPU_AND_GPU* | CPU_AND_NE | ALL |
|---|---|---|---|---|
| head_L9 (iOS17) | 7.40 / 7.71 | 8.41 / 14.35 | 16.14 / 17.15 | 16.13 / 16.99 |
| head_L10 grouped (iOS17) | 7.95 / 8.21 | 8.74 / 14.80 | 16.43 / 16.90 | 16.54 / 17.15 |
| head_L10_top32 (iOS17) | 8.42 / 9.35 | 10.18 / 19.54 | 14.77 / 15.38 | 22.04 / 25.07 |
| head_L11 (iOS17) | 13.01 / 14.80 | 10.99 / 19.89 | 18.81 / 20.54 | 22.16 / 24.32 |
| head_L10_308 (iOS17) | 22.83 / 24.60 | 13.36 / 14.74 | 41.53 / 45.85 | 34.61 / 36.28 |
| tail_L10_b1 (iOS17) | 1.47 / 1.65 | 1.76 / 3.05 | 0.60 / 0.64 | 0.58 / 0.63 |
| tail_L10_b3 (iOS17) | 3.35 / 3.59 | 3.37 / 7.19 | **1.68 / 1.76** | 1.81 / 2.03 |
| head_L9 (iOS18) | 7.59 / 8.41 | 21.41 / 33.12 | 16.33 / 17.18 | 16.37 / 21.15 |
| head_L10 grouped (iOS18) | 8.97 / 10.95 | 23.64 / 35.22 | 16.62 / 17.40 | 16.46 / 17.04 |
| head_L10_top32 (iOS18) | 8.46 / 9.32 | 23.34 / 37.46 | 13.83 / 15.05 | 13.79 / 15.18 |
| head_L11 (iOS18) | 9.11 / 10.34 | 24.49 / 36.32 | 16.84 / 18.18 | 16.67 / 18.08 |
| head_L10_308 (iOS18) | 14.77 / 15.53 | 27.88 / 38.21 | 32.02 / 33.22 | 32.01 / 33.72 |
| tail_L10_b1 (iOS18) | 1.33 / 1.49 | 4.97 / 8.43 | 0.52 / 0.57 | 0.52 / 0.56 |
| tail_L10_b3 (iOS18) | 3.26 / 3.78 | 7.45 / 12.05 | **1.52 / 1.60** | 1.53 / 1.63 |

\*GPU numbers swung 2-3× between runs (head_L10 8.7 ms in one run, 23.6 ms in the next). The GPU is shared with the owner's display and apps, so treat GPU numbers as unreliable. CPU and ANE numbers were stable within about 5% across reruns.

ANE load (compile) time was 10-15 s for a 224 head and 22-46 s for 308, paid on every `MLModel()` load from an .mlpackage in Python. Tail loads in 0.3-0.6 s.

**Where the ANE head time goes** (`ablate2.py`, iOS17, CPU_AND_NE, 3 interleaved rounds × 100 runs, median p50):
| Stage | p50 ms |
|---|---|
| backbone L10 only (ImageType in, residual out) | 2.78 |
| backbone, fp16 tensor input instead of ImageType | 3.34 |
| + SAE encoder, `featureMax` + residual out | 3.06 |
| + SAE, full `z` [1,256,8192] fp16 out (4 MB) | 4.23 |
| + grouped topk, values only | 9.78 |
| + top32, values only | 9.36 |
| full head_L10 grouped (values + 3 int index outputs) | 16.49 |
| full head_L10_top32 | 14.05 |
| topk-only model on CPU_ONLY (z in → grouped indices + values) | 1.15 |
| numpy argpartition grouped top-k on z (reference) | 5.42 |

**Workaround that wins, split head** (`split.py`): stage 1 on CPU_AND_NE (backbone + SAE → `z`, `featureMax`, `residual`), then stage 2 on CPU_ONLY (grouped topk → `indices_g*`, `values`). Both are plain Core ML models with the same ops, so outputs equal the fused model's CPU/ANE parts.
| Target / size | stage 1 p50 | end-to-end p50 / p95 |
|---|---|---|
| iOS17 224 | 4.26 | **5.51 / 5.97** |
| iOS18 224 | 4.18 | **5.44 / 5.86** |
| iOS17 308 | 9.16 | 11.51 / 12.05 |
| iOS18 308 | 8.95 | 11.30 / 11.69 |

- Per-group vs single top-32 cost: on the ANE the grouped version costs +0.4 ms (values only) to +2.4 ms (full, because of the extra int outputs). On CPU it is about the same (7.95 vs 8.42 ms). In the split layout the CPU stage-2 topk is 1.15 ms total, so the group layout is effectively free there.
- iOS17 vs iOS18 (SDPA): on the ANE, the tail gets about 10% faster with iOS18 (0.60 → 0.52 ms b1, 1.68 → 1.52 ms b3). The head and split stage 1 are within noise (4.26 → 4.18 ms). The iOS17 target already meets the requirement, and iOS18 is marginally faster.
- Layer choice: L9, L10 and L11 cost about the same on the ANE because topk dominates. In the split layout the difference is about 0.3 ms per block (tail: 2 blocks ≈ 0.5 ms).

## What failed and workarounds
1. **int concat in-graph → whole model off the ANE.** Fix: emit group-local int32 index tensors separately; the app adds offsets. Verified 274/279 ops on the ANE.
2. **topk + int outputs are slow on the ANE** (≈ 6.5 ms topk + ≈ 6.5 ms int outputs/cast vs 3 ms backbone+SAE). Fix: split into ANE stage 1 + CPU top-k stage 2 (5.5 ms vs 16.5 ms). Moving `z` (4 MB fp16) between the two stages is included in that number.
3. **Fused top32 on GPU gives wrong top-k.** Not hit by the grouped or split layouts. Avoid the GPU compute unit for any model containing topk, or verify per OS.
4. **Per-channel ImageType scale rejected** by ct 9.0 (shape error). Fix: in-graph normalization (done), or fold 1/std into the patch-embed conv.
5. fp16 indices as a way around the int concat: incorrect above 2048. Rejected.

## Recommendation for the design
- Change "Fused Core ML package: backbone + SAE encoder, top-k computed in-model" to: **ANE model `LiveScopeEncoder` (ImageType 224 → `z` fp16 [1,256,8192], `featureMax` [1,8192], `residual` [1,261,384]) + CPU model `LiveScopeTopK` (z → `indices_g0/1/2` int32 local, `values` [1,256,32])**, both inside one mlpackage folder or as 2 models. The 4 MB-per-frame concern in the design applies to sending z off-device or into Swift arrays. Handing z between two Core ML models costs about 1 ms here, but must be re-measured on the A18 Pro. A Swift/Accelerate top-k over z is an alternative to stage 2 (numpy took 5.4 ms; vDSP should be faster, untested).
- Keep the per-group (Matryoshka) top-k layout 8/8/16. It is free in the split layout and directly feeds the coarse → fine "zoom".
- Tail batch 3 on the ANE is 1.5-1.7 ms. The causal demo (original/ablated/control) is cheap enough to run every frame.
- Target iOS17 minimum. Optionally build iOS18 for the SDPA op (≈ 10% faster tail). It is not needed for the gates.
- 308 input roughly doubles ANE time (11.3 ms split). Keep 224 as the default, with 308 as an option after the phone check.
- Compute units in the app: stage 1 `.cpuAndNeuralEngine`, stage 2 `.cpuOnly`, tail `.cpuAndNeuralEngine`. Avoid `.cpuAndGPU` / `.all` for graphs with topk (issue 3).
- Ship compiled `.mlmodelc` in the bundle. The 10-15 s ANE compile on first load must be hidden behind the launch screen, or checked on device for caching.

## Open [verify] items
- [verify] All latency numbers are Mac M4 Pro via Python. The iPhone 16 Pro (A18 Pro) numbers need the owner's device (week-1 gate p50 ≤ 25 ms): **needs manual check**.
- [verify] ANE compile time and caching on iOS (first launch vs later launches).
- [verify] Cost of passing a 4 MB `MLMultiArray` from stage 1 to stage 2 in Swift (zero-copy via `MLPredictionOptions.outputBackings` or not).
- [verify] Whether the GPU fused-topk bug also appears on iOS. It is avoided by the recommended layout either way.
- [verify] Parity with a trained SAE (random init here; θ-boundary flips may differ).
- [verify] Folding the normalization into the patch-embed conv (would drop the in-graph sub/div; tiny gain).

## Sources
- DINOv2 hub classifiers (head input definition, weight URL pattern): https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py
- DINOv2 weights: https://dl.fbaipublicfiles.com/dinov2/dinov2_vits14/dinov2_vits14_reg4_pretrain.pth , https://dl.fbaipublicfiles.com/dinov2/dinov2_vits14/dinov2_vits14_reg4_linear_head.pth
- coremltools releases (torch support): https://github.com/apple/coremltools/releases
- coremltools image inputs (scale then per-channel bias): https://apple.github.io/coremltools/docs-guides/source/image-inputs.html
- coremltools ImageType API: https://apple.github.io/coremltools/source/coremltools.converters.mil.input_types.html
- Everything else (op lists, parity, latency, ANE eligibility) was measured locally; scripts are in `/tmp/livescope-spikes/a/` and raw JSON in `/tmp/livescope-spikes/a/models/*.json`.
