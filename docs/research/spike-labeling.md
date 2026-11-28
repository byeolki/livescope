# Spike C: labelling cost and time

- Date: 2026-11-28. Author: conductor. Type: desk estimate (no GPU was rented and nothing was run). Every number marked [verify] is re-measured at the start of rental R2 with `vllm bench` on the real prompts.

## Goal
Check that labelling all 8,192 features with a VLM, plus scoring each label on held-out crops, fits one short rental and a negligible budget, and pick the model.

## Model choice
| Option | Licence | vLLM support | Notes |
|-|-|-|-|
| Qwen3-VL-8B-Instruct | Apache-2.0 (https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct) | yes, `Qwen3VLForConditionalGeneration` (https://docs.vllm.ai/en/latest/models/supported_models.html) | released Oct 2025 (https://www.marktechpost.com/2025/10/14/alibabas-qwen-ai-releases-compact-dense-qwen3-vl-4b-8b-instruct-thinking-with-fp8-checkpoints/); chosen |
| Qwen2.5-VL-7B-Instruct | Apache-2.0 (https://huggingface.co/Qwen/Qwen2.5-VL-7B-Instruct) | yes | fallback; vLLM recipe with published throughput |
| MobileCLIP as scorer | research-only weights (https://raw.githubusercontent.com/apple/ml-mobileclip/main/LICENSE_MODELS) | - | dropped (ADR-008) |

The bf16 weights of an ~8-9B model take about 17-18 GB [verify exact parameter count], leaving ~12 GB of the 5090's 32 GB (https://techpowerup.com/review/nvidia-geforce-rtx-5090-founders-edition) for KV cache; prompts are short (< 500 tokens), so a batch of 128+ concurrent sequences fits.

## Workload
Eligible features (not dead, not dense, >= 24 example images): assume 7,000 of 8,192 (upper bound 8,192).

| Call | Image | Image tokens | Text in | Out | Calls |
|-|-|-|-|-|-|
| Label | 512x384 grid of 12 crops | 16 x 12 = 192 (Qwen3-VL: 16 px patches with 2x2 merge = 32 px per token, https://arxiv.org/pdf/2511.21631v1) | ~170 | ~20 (max 48) | 7,000 |
| Score (x2 trials) | 512x256 grid of 8 crops | 16 x 8 = 128 | ~100 | ~15 | 14,000 |

Totals: about 21,000 requests, 7,000 x 362 + 14,000 x 228 = **5.7M input tokens**, 7,000 x 20 + 14,000 x 15 = **0.35M output tokens**.

## Time estimate
- Prefill, compute-bound: 2 x 8.5e9 parameters x 5.7M tokens = 9.7e16 FLOP. The 5090 has ~209 dense bf16 tensor TFLOPS with fp32 accumulate (https://aiwiki.ai/wiki/nvidia_geforce_rtx_5090, secondary source); at 30-40% utilisation that is 63-84 TFLOPS, so **19-26 min**. The vision encoder adds a small fraction (a few hundred million parameters on 128-192 tokens).
- Decode, bandwidth-bound: each step reads ~17 GB of weights at 1,792 GB/s, ~10 ms per step; at 128 concurrent sequences that is ~12k tokens/s, so 0.35M tokens take **~30 s**.
- Request-rate cross-check: the vLLM recipe for Qwen2.5-VL-7B reports 13.09 req/s on VisionArena-Chat (GPU not stated, https://docs.vllm.ai/projects/recipes/en/latest/Qwen/Qwen2.5-VL.html). At a conservative 4-13 req/s, 21,000 requests take **27-88 min**.
- Fixed costs: model download (~17 GB, 3-10 min), vLLM start (~2 min), crop rendering on CPU (41,620 images decoded once; < 10 min with 16 cores).

**Estimate: 0.5-1.5 GPU hours** for labelling and scoring together, inside rental R2 (budget <= 4 h including stats and causal eval).

## Cost
At vast.ai RTX 5090 prices of roughly $0.49-1.12/h, median ~$0.78/h on 2026-11-10 (https://getdeploying.com/gpus/nvidia-rtx-5090): **$0.25-1.70** for labelling. R2 in total (<= 4 h) stays under $5.

## Quality controls built into the plan
- Labels come from ranks 1-12; scoring uses ranks 13-24 and random negatives the labeller never saw, so a label that only fits the shown crops scores low. This follows detection scoring for text SAEs (https://arxiv.org/abs/2410.13928).
- Thresholds (confidence >= 0.75, consistency >= 3) are calibrated against the owner's 50-feature review; see [03-ml-pipeline.md](../design/03-ml-pipeline.md) section 8.
- Known weakness: VLM judges share the labeller's biases; the owner review is the real accuracy number (SC6), and similarity-based scores are only proxies (https://openreview.net/pdf/8956b38ea01928516e77935e2bfddc6ef8d85d4c.pdf).

## Recommendation
Qwen3-VL-8B-Instruct via vLLM offline batch, temperature 0, in rental R2 right after `livescope stats`. No separate rental needed. If vLLM fails to load Qwen3-VL on the box's CUDA/driver, switch to Qwen2.5-VL-7B with the same prompts.

## Open [verify] items
- Exact Qwen3-VL-8B parameter count and bf16 memory; tokens per image as counted by the real processor (vLLM's preprocessing differs slightly from `qwen_vl_utils`).
- Measured req/s on the 5090 with our prompts (first 500 features, then extrapolate).
- vLLM and CUDA versions on the rented image support the 5090 (Blackwell, sm_120).
