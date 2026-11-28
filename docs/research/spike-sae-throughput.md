# Spike B: SAE training and activation-extraction throughput

- Date: 2026-11-28. Worker: livescope ml worker. Throwaway code: `/tmp/livescope-spikes/b/` (not in git).
- Bottom line: SAE training compute is tiny (40-57 MFLOP per token). On a 5090, 100-500M tokens is **minutes of GPU math, under 1 h even with a 3-5× slack factor**. The ≤ 8 h gate is not at risk. The real costs are (1) getting ImageNet onto the box, (2) JPEG decode CPU cores, and (3) on Apple MPS, `torch.topk`, which is slower than all the matmuls combined.


> Conductor note (2026-11-28, added when copying this report to `docs/research/`): the spike was briefed with ImageNet-sized options, but the design trains on COCO 2017 train + unlabeled (~241k images, ~38 GB as zips; ADR-004) with streaming (option c). Applying this report's rates: 200M tokens at 128 patches per view = ~1.56M image views (~6.5 epochs), ~6.5 min of extraction at 4k img/s, and ~1.56M JPEG decodes, which need >= 16 vCPUs to keep pace. The ImageNet download bottleneck does not apply; the COCO download (~38 GB) takes minutes on a >= 1 Gbps host.

## Goal
Measure the throughput of a minimal Matryoshka BatchTopK SAE (384 → 8192, prefixes 512/2048/8192, k=32) on this Mac and extrapolate to a vast.ai RTX 5090 for 100M / 200M / 500M tokens. Estimate the time and disk needed for DINOv2 activation extraction.

## Setup
- Hardware: MacBook Pro M4 Pro (12 CPU cores, 24 GB unified memory), macOS 27.0.1. All runs under `nice -n 10`, each < 10 min, headless.
- Software: Python 3.12.11, torch 2.7.0 (MPS backend), Pillow 13.0.0.
- Data: synthetic. Each token is a sparse combination (16 of 16,384 random unit directions, coefficients U[0,3]) plus 0.05 Gaussian noise. 8 pre-generated batches are cycled on-device, so data loading is excluded.

## Method
`sae_bench.py`, written from scratch:
- Encoder `pre = ReLU((x - b_dec) W_enc + b_enc)`.
- **BatchTopK**: keep the top `k·B` activations across the whole batch (k=32 per token on average).
- **Matryoshka loss**: sum over m ∈ {512, 2048, 8192} of the MSE of the reconstruction from latents [0, m). The prefix reconstructions share partial sums, so the decoder cost equals one full decode.
- **Decoder**: unit-norm rows. The gradient component parallel to each row is projected out before the step, and rows are renormalized after it.
- **Aux-k**: k_aux = 512 on dead latents (no fire for 10M tokens). Coefficient 1/32. The target is the detached residual of the full reconstruction.
- Optimizer: Adam, lr 3e-4.
- Two variants:
  - **naive**: exact `flat.topk(k·B)` over B×8192, and a dense aux path (topk-512 over all 8192 columns, masked to the dead set). The aux path always runs, as a worst case.
  - **fast**: BatchTopK threshold from a 2^20-element random sample of `pre` (approximate). The aux path runs only over the dead columns (10% simulated dead = 819 columns, so the cost is real).
- Timing: 20 warmup steps, then 200 steps (MPS) or 100 steps (CPU), with `torch.mps.synchronize()` around the timed loop.
- Memory: MPS `driver_allocated_memory`; CPU process max RSS.
- FLOPs: `torch.utils.flop_counter.FlopCounterMode` (matmul-type ops only) on one forward + backward at B=1024, divided by B. The same tool was used on the DINOv2 forward pass at 224.

## Results

### Mac SAE training throughput (M4 Pro)
| Device | Variant | Batch | steps/s | tokens/s | Peak memory |
|---|---|---|---|---|---|
| MPS | naive | 4096 | 2.74 | 11,214 | 3.7 GB |
| MPS | fast | 4096 | 4.86 | 19,910 | 2.4 GB |
| MPS | naive | 8192 | 1.39 | 11,411 | 11.6 GB |
| MPS | fast | 8192 | 2.99 | 24,482 | 9.0 GB |
| CPU | naive | 4096 | 3.67 | 15,023 | 2.0 GB RSS |
| CPU | fast | 4096 | 5.27 | 21,573 | 1.6 GB RSS |
| CPU | naive | 8192 | 1.74 | 14,274 | 3.7 GB RSS |
| CPU | fast | 8192 | 3.21 | **26,305** | 2.8 GB RSS |

**Where MPS time goes** (`profile_parts.py`, B=4096, ms per call):
| Op | ms |
|---|---|
| encoder matmul + ReLU (4096×384×8192) | 11.8 |
| dense decoder matmul | 7.4 |
| **exact batch topk** (k = 131,072 over 33.5M) | **97.1** |
| full sort for threshold | 116.6 |
| `kthvalue` | not implemented on MPS |
| sampled-quantile threshold + mask | 14.2 |
| per-row topk k=32 | 48.0 |
| per-row topk k=512 (aux) | 52.4 |

MPS topk is the bottleneck (≈ 150 ms of the ≈ 365 ms naive step at B=4096). The matmuls run at only about 2 TFLOPS. CPU beats MPS here because of that topk cost. On CUDA, `torch.topk` uses radix select and should not dominate the same way ([verify] on the 5090).

### FLOPs per token (measured with FlopCounterMode)
| Item | FLOPs |
|---|---|
| SAE train step, naive (enc fwd+bwd, dec fwd+bwd, dense aux dec fwd+bwd) | **56.6 MFLOP / token** |
| SAE train step, fast (aux over 10% of columns) | **39.6 MFLOP / token** |
| Analytic cross-check: one 384×8192 matmul = 6.29 MFLOP/token; encoder 2× (no input grad), decoder 3×, aux decoder 3× | 50.3 MFLOP (the counter also counts the aux scatter/grad path) |
| DINOv2-S/14-reg forward at 224 (261 tokens), 12 blocks | **11.2 GFLOP / image** |
| truncated to 10 blocks (L=10 extraction) | **9.35 GFLOP / image** |

### RTX 5090 extrapolation
Specs used:
- FP32 (non-tensor) 104.8 TFLOPS.
- FP16/BF16 tensor dense with FP32 accumulate ≈ 209.5 TFLOPS. The 419 TFLOPS figure is FP16-accumulate or sparse; sources disagree, so this is [verify] ([Puget](https://pugetsystems.com/labs/articles/nvidia-geforce-rtx-5090-amp-5080-ai-review), [Igor's Lab](https://www.igorslab.de/en/nvidia-geforce-rtx-5090-founders-edition-review-the-600-watt-powerhouse-in-gaming-and-lab-tests/1/), [NVIDIA forum](https://forums.developer.nvidia.com/t/rtx-5090-peak-bf16-tensor-tflops/350543)).
- TF32 dense: unclear (≈ 105 assumed, [verify]).
- Memory: 32 GB GDDR7, 1.79 TB/s ([TechPowerUp FE](https://techpowerup.com/gpu-specs/nvidia-geforce-rtx-5090-founders-edition.b12225)).

Utilization is assumed at 30-50%.

**SAE training, matmul-bound estimate:**
| Precision | Effective TFLOPS (30-50%) | tokens/s, naive (56.6 MF) | tokens/s, fast (39.6 MF) |
|---|---|---|---|
| FP32 / TF32 ≈ 105 | 31-52 | 0.56M-0.93M | 0.79M-1.32M |
| BF16 autocast ≈ 209.5 | 63-105 | 1.1M-1.85M | 1.6M-2.6M |

| Tokens | FP32 naive | BF16 fast | With a 3-5× slack factor for topk, elementwise ops and memory traffic (on top of FP32 naive) |
|---|---|---|---|
| 100M | 1.8-3.0 min | 0.6-1.0 min | 5-15 min |
| 200M | 3.6-6.0 min | 1.3-2.1 min | 11-30 min |
| 500M | 9-15 min | 3.2-5.2 min | 27-75 min |

- Memory-traffic sanity check: about 15 passes over 8192-wide fp32 activations per token ≈ 0.5 MB/token. At about 0.9 TB/s effective that is ≈ 1.8M tokens/s, the same order as the FLOP bound. So "minutes, not hours" holds either way.
- GPU memory at B=8192 was about 9-12 GB on MPS, which fits in 32 GB. B=16384 should also fit ([verify]).
- For comparison, **this Mac (CPU, fast) does 26k tokens/s → 100M tokens ≈ 1.1 h, 200M ≈ 2.1 h**. A full SAE training run is therefore feasible without a GPU, on freeride (home server) or locally, if the activations exist. Running it on this Mac would conflict with the "keep m4pro responsive" rule, so this is only a fallback.

### Extraction
- Mac MPS, truncated backbone (10 blocks, includes the random-64-patch gather and fp16 copy to CPU): fp32 127 / 140 img/s (batch 32 / 64), **fp16 168 / 190 img/s**. That is about 1.8 TFLOPS effective.
- 5090 estimate: 9.35 GFLOP/img ÷ (63-105 TFLOPS BF16 at 30-50%) → **6.7k-11k img/s** compute-bound. ViT-S is small, so kernel launch and attention overheads probably cap it lower. **3k-6k img/s is a realistic planning range** ([verify]: 2 minutes of benchmarking on the rented box).
- JPEG decode + resize-256 + center-crop-224 (`jpeg_bench.py`, Pillow 13, synthetic 500×375 q90 JPEGs, 84 KB average): **≈ 795 img/s on one M4 Pro core**. `draft()` DCT downscaling gave no gain at this size, because it only helps at ≥ 2× reduction. Cloud x86 vCPUs (hyperthreads) are typically 2-3× slower per thread, so ≈ 250-400 img/s/vCPU is assumed ([verify]). Feeding 4k img/s therefore needs **≈ 10-16 vCPUs of decode workers**. Pick a vast.ai offer with ≥ 16 vCPUs, or the CPU becomes the bottleneck. GPU JPEG decode (nvJPEG / DALI) is an option if cores are scarce ([NVIDIA blog](https://developer.nvidia.com/blog/leveraging-hardware-jpeg-decoder-and-nvjpeg-on-a100/)).
- ImageNet-1k train: 1,281,167 images, gated by the ImageNet terms ([HF ILSVRC/imagenet-1k](https://huggingface.co/datasets/ILSVRC/imagenet-1k)). Size is about 140-150 GB ([verify]; not found in the sources above). **Download time is likely the single largest item** (about 140 GB at 100-300 MB/s ≈ 8-25 min, depending on the host's link).

| Plan | Tokens | Disk (fp16, 384-d) | GPU time @ 4k img/s | Decode cores |
|---|---|---|---|---|
| (a) 1.28M images × 64 patches | 82M | **63 GB** | ≈ 5.3 min | ≥ 16 vCPU for 4k img/s |
| (b) 240k images × 256 patches | 61M | **47 GB** | ≈ 1 min | the same per image, 5× fewer images |
| (c) streaming extract + train, no storage | any | 0 GB (plus the dataset itself) | 100M tokens = 1.56M image passes ≈ 6.5 min; 500M = 7.8M passes (≈ 6 ImageNet epochs) ≈ 33 min | the same; decode runs every epoch |

Disk formula: images × patches × 384 × 2 B. (a) 1.28M × 64 × 768 B = 62.9 GB. (b) 240k × 256 × 768 B = 47.2 GB. Both fit in RAM-backed shards only on large instances, so plan local NVMe ≥ 250 GB (dataset 150 GB + activations 63 GB + checkpoints).

Note on (b): 256 patches from the same image are highly correlated, so 61M tokens from 240k images carry much less diversity than 82M tokens from 1.28M images. Shuffling across images is required either way.

## What failed and workarounds
1. **Exact BatchTopK on MPS is slow** (97 ms per step for topk alone at B=4096). Workaround: a threshold from a 1M random sample (14 ms), giving 1.8-2.1× faster steps. It is approximate: the number of kept activations varies slightly per batch. On CUDA, use exact topk first and measure.
2. **`torch.kthvalue` is not implemented on MPS** (torch 2.7). Not needed with the sampled threshold.
3. **The dense aux-k path costs as much as the main decoder.** Workaround: gather the dead columns only (cost scales with the dead fraction; 10% simulated here).
4. The explained variance printed after 200 synthetic steps (0.3-0.55) only shows that the loop learns. It is not a quality measure; the real EV gate (≥ 75%) needs real activations.

## Recommendation for the design
- Keep the SAE spec as designed (384 → 8192, groups 512/2048/8192, k=32, aux-k 512). Train **200M-500M tokens**: it is minutes-to-an-hour on a 5090, so token count is limited by data diversity, not GPU time.
- **Prefer (c) streaming extract + train**, or (a) for reruns. (a) costs 63 GB once and lets the SAE be retrained (hyperparameters, k, groups) without touching JPEGs again. Since GPU time is cheap, store (a) on the rented NVMe for the session, then stream several epochs from it. Skip (b).
- For inference, record a global threshold θ during training: the running mean of the smallest kept BatchTopK value. This is the θ the Core ML head needs (Spike A uses one global θ).
- Rent a 5090 offer with **≥ 16 vCPUs, ≥ 64 GB RAM, ≥ 250 GB NVMe, ≥ 1 Gbps download**. The CPU and the download link are the bottlenecks, not the GPU.
- Use bf16 autocast for extraction (the backbone forward). Keep the SAE in fp32 (TF32 matmuls); its compute is negligible, and fp32 avoids precision issues in the decoder normalization.
- Fallback with no GPU: extraction is the only GPU-heavy part (Mac MPS 190 img/s → 1.28M images ≈ 1.9 h; heavy, and needs the owner's OK). SAE training on CPU is 1-2 h per 100-200M tokens (freeride candidate).

## Open [verify] items
- [verify] 5090 tensor TFLOPS (BF16 FP32-accumulate dense 209.5 vs 419) and TF32 dense, from NVIDIA's Blackwell whitepaper.
- [verify] Exact CUDA `torch.topk(k·B)` cost at B=8192-16384 on the 5090 (the 2-minute benchmark on rental).
- [verify] Real 5090 ViT-S/14 extraction img/s at bf16 batch 256.
- [verify] Per-vCPU JPEG decode rate on the rented host (real ImageNet JPEGs, average ≈ 110 KB), and the ImageNet train size in GB.
- [verify] Explained variance and dead-latent fraction on real DINOv2 activations (week-1 gate: EV ≥ 75%, dead < 10%).

## Sources
- RTX 5090 FP32 / BF16 figures: https://pugetsystems.com/labs/articles/nvidia-geforce-rtx-5090-amp-5080-ai-review , https://www.igorslab.de/en/nvidia-geforce-rtx-5090-founders-edition-review-the-600-watt-powerhouse-in-gaming-and-lab-tests/1/ , https://forums.developer.nvidia.com/t/rtx-5090-peak-bf16-tensor-tflops/350543 , https://flopper.io/gpu/nvidia-geforce-rtx-5090-32gb/spec-sheet
- RTX 5090 memory (32 GB GDDR7, 512-bit, 1.79 TB/s): https://techpowerup.com/gpu-specs/nvidia-geforce-rtx-5090-founders-edition.b12225 , https://www.nvidia.com/en-us/geforce/graphics-cards/50-series/rtx-5090.html
- ImageNet-1k image counts and gating: https://huggingface.co/datasets/ILSVRC/imagenet-1k
- GPU JPEG decode (nvJPEG): https://developer.nvidia.com/blog/leveraging-hardware-jpeg-decoder-and-nvjpeg-on-a100/
- JPEG decoder comparison (libjpeg-turbo-based decoders fastest): https://arxiv.org/abs/2501.13131
- All Mac numbers were measured locally: `/tmp/livescope-spikes/b/results.jsonl`, `extract.json`, and the script outputs above.
