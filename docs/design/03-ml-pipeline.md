# 03 ML pipeline

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Throughput and time estimates come from [spike-sae-throughput.md](../research/spike-sae-throughput.md) and [spike-labeling.md](../research/spike-labeling.md); conversion facts from [spike-coreml-export.md](../research/spike-coreml-export.md).

## 1. Backbone and read point

- Model: DINOv2 ViT-S/14 with 4 registers (`dinov2_vits14_reg` from `facebookresearch/dinov2` torch hub), Apache-2.0 code and weights (https://github.com/facebookresearch/dinov2). 12 blocks, width 384, patch 14.
- Input: 224x224 RGB, ImageNet mean (0.485, 0.456, 0.406) and std (0.229, 0.224, 0.225). Tokens: 1 CLS + 4 registers + 256 patches (16x16, row-major from the top-left), 261 in total. The position embedding is interpolated once to the 16x16 grid at load time and stored as a constant, so the exported graph has no interpolation op.
- Read point ("layer 10"): the residual stream output of the 10th of 12 blocks, `blocks[9]` in the DINOv2 code, before the final norm. Only the 256 patch tokens feed the SAE; CLS and registers pass through untouched (the causal tail needs them).
- Why layer 10 (ADR-003): late layers hold the most semantic patch features (saev reads layer 11 of 12 for DINOv2-B, https://arxiv.org/html/2502.06755v2), and layer 10 still leaves two blocks for the downstream readout of the causal demo, so an ablation has to propagate through attention, not just a linear head. Fallback: layer 11 if hand-checked features are poor (trigger in [10-risks.md](10-risks.md)).
- Readout head for the causal demo: the official DINOv2 ViT-S/14-reg ImageNet linear head with `layers=1`, whose input is concat(final-norm CLS, mean of final-norm patch tokens), 768 -> 1000 (https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py). Chosen over the default 4-layer head because the 4-layer head also reads CLS tokens from blocks 8 and 9, which would force extra tail inputs (ADR-010).

## 2. Datasets

| Use | Dataset | Size | Licence | Why |
|-|-|-|-|-|
| SAE training activations | COCO 2017 `train2017` + `unlabeled2017` | 118,287 + ~123k images, ~38 GB as zips [verify unlabeled count on download] | Images: Flickr licences per image, used under the COCO terms (images must follow the Flickr Terms of Use); annotations CC BY 4.0 (https://cocodataset.org/#termsofuse). We use images only, nothing is redistributed. | Scene-centric photos (rooms, streets, tables, people with objects) match what a phone camera sees far better than object-centred ImageNet; two direct zip downloads, no gating. |
| Held-out training eval | 2,000 images removed from `train2017` by seeded id hash | 512k patch tokens | as above | Measures reconstruction on the training distribution. |
| Feature statistics, example crops, labels | Open Images V7 `validation` | 41,620 images (https://storage.googleapis.com/openimages/web/factsfigures_v7.html) [verify download size] | Images listed as CC BY 2.0, with per-image `Author`, `AuthorProfileURL`, `OriginalURL`, `License` in the image-info CSV (https://storage.googleapis.com/openimages/web/download_v7.html) | Crops are shown publicly in the app; CC BY 2.0 allows that with attribution, and the CSV gives us the author for every crop. A different dataset from training also shows features generalise. |
| App sample photos | The owner's own photos (12, shot for the demo) | 12 | owner's | No licence question; fallback: 12 Open Images val photos with attribution. |

Rejected (ADR-004): ImageNet-1k (gated, terms allow only non-commercial research and educational use and are silent on redistributing derived artefacts and images, https://huggingface.co/datasets/ILSVRC/imagenet-1k; 167 GB; object-centred); SA-1B (research-only licence, https://ai.meta.com/datasets/segment-anything/); LAION (provenance). Open Images train for SAE training was rejected for size and download time on a rented box; it is the fallback if COCO features look too narrow.

Every image used for a crop must have `License` equal to the CC BY 2.0 URL in the CSV; others are skipped. `attributions.json` (section 10) lists author, original URL and licence for each bundled crop.

## 3. Activation streaming and sampling

Activations are produced on the fly on the GPU and never written to disk for the main run (ADR-005): storing 200M tokens x 384 x fp16 would take ~150 GB, while recomputing them costs roughly the same GPU time as the SAE update itself (spike B).

- Views: each epoch visits every training image once in a seeded random order. One view per visit: `RandomResizedCrop(224, scale=(0.35, 1.0), ratio=(3/4, 4/3))`, horizontal flip p=0.5, no colour jitter. Each epoch uses fresh augmentation.
- Patch sampling: 128 of the 256 patch tokens per view, sampled uniformly without replacement (halves correlation between neighbouring tokens at the same cost).
- Shuffle buffer: a GPU ring buffer of 4M tokens (~31k views, 3.1 GB fp16). Each training batch draws 4,096 tokens uniformly from it; the producer refills it so every token is used about once.
- Normalisation (fitted once on 1M tokens before training, stored in the checkpoint): mean vector `mu` (384) and scalar `c = sqrt(384) / mean(||x - mu||)`, so the SAE sees `x_n = c * (x - mu)` with mean squared norm near 384. The export folds `mu` and `c` into the graph.
- Data loading: 16 CPU worker processes decode JPEG and resize (pillow-simd or torchvision.io decode on CPU); the rented box must have >= 16 vCPUs, since spike B measured ~795 images/s per M4 Pro core and assumes ~250-400 per cloud vCPU [verify on the rented host in the first minutes].
- Token budget: 200M training tokens (~6.5 epochs of 31M tokens) (ADR-006). The only documented DINOv2 SAE budget found is ~100M patch tokens (saev, https://arxiv.org/html/2502.06755v2); 200M gives margin for the larger dictionary at the same expansion.

## 4. SAE architecture

Matryoshka BatchTopK SAE (ADR-002).

- Shapes: `W_enc` [384, 8192], `b_enc` [8192], `W_dec` [8192, 384] with unit-norm rows, `b_dec` [384].
- Encode: `pre = (x_n - b_dec) @ W_enc + b_enc`; `a = ReLU(pre)`.
- Training sparsity (BatchTopK, https://arxiv.org/html/2412.06410): across a batch of B tokens, keep the B*k largest entries of `a` (k = 32), zero the rest. The number of active features varies per token, averaging 32.
- Inference sparsity: `z = a * (a > theta)`, one global threshold `theta` = the mean over the last 2,000 training steps of each batch's smallest kept activation (the BatchTopK paper's rule). Expected mean L0 about 32; measured and reported.
- Matryoshka groups: nested prefixes m in {512, 2048, 8192} (groups G0 = features 0-511, G1 = 512-2047, G2 = 2048-8191). Prefix sizes follow the paper's geometric spacing scaled to our dictionary (https://arxiv.org/html/2503.17547 used 2,048 to 65,536 for 65k latents).
- Decode with prefix m: `xhat_m = z[:, :m] @ W_dec[:m] + b_dec`.

## 5. Training

- Loss: `L = mean over m of ||x_n - xhat_m||^2 / ||x_n - mean(x_n)||^2` (normalised MSE per prefix, averaged over the 3 prefixes) `+ (1/32) * L_aux`.
- Aux-k loss for dead features: residual `e = x_n - xhat_8192`; take the top `k_aux = 512` pre-activations among features dead in the last 5M tokens, decode them without `b_dec`, `L_aux = ||e - ehat||^2 / ||e||^2`. Skipped when no feature is dead.
- Optimiser: Adam (beta 0.9, 0.999), lr 2e-4, 1,000 warmup steps, constant, linear decay to 0 over the last 20% of steps; gradient clipping at 1.0; batch 4,096 tokens; 48,828 steps for 200M tokens.
- Decoder constraint: after each step renormalise `W_dec` rows to unit norm; before the step remove the gradient component parallel to each row.
- Initialisation: `W_dec` rows random unit vectors, `W_enc = W_dec^T`, `b_enc = 0`, `b_dec = 0` (the data mean is already removed).
- Precision: bf16 autocast for the backbone forward, fp32 master weights and fp32 SAE matmuls with TF32 enabled.
- Logging: every 500 steps append to `metrics.jsonl`: step, tokens, loss terms, normalised MSE per prefix, L0 total and per group, dead fraction total and per group, theta estimate, tokens/s, GPU memory.
- Checkpointing: every 2,500 steps and at the end, keep the last 3. Resuming from the latest checkpoint restores model, optimiser, scheduler, RNG and loader position, so a preempted rental loses at most ~5 minutes.
- Time budget: <= 8 h on one RTX 5090 (gate SC4). Spike B: ~57 MFLOP per token per step, so 200M tokens take an estimated 11-30 min including a 3-5x slack factor; extraction runs at an estimated 3k-6k images/s and is paced by JPEG decoding (~250-400 images/s per cloud vCPU), hence >= 16 vCPUs. Use exact `torch.topk` for BatchTopK on CUDA first and time it in the first 2 minutes [verify].
- Spare SAE: the same config is also trained at layer 11 in R1 (ADR-020), exported and kept as the R5 fallback.

## 6. Metrics (gate SC4)

Computed by `livescope eval` on (a) the 2,000 held-out COCO images, all 256 patches (512k tokens), and (b) 2,000 Open Images val images:

| Metric | Definition | Gate or target |
|-|-|-|
| Explained variance `EV_m` | `1 - sum ||x_n - xhat_m||^2 / sum ||x_n - mean(x_n)||^2` for m = 512, 2048, 8192, inference sparsity | EV_8192 >= 0.75 (gate); EV_512 and EV_2048 reported |
| L0 | mean active features per token, total and per group | reported; expected ~32 |
| Dead fraction | features with zero activations across the full Open Images val statistics pass (10.6M tokens) | < 10% (gate), per group reported |
| Dense fraction | features active on > 15% of patches | reported; dense features are hidden from the rail |
| Classifier agreement | replace the 256 patch tokens at layer 10 with the SAE reconstruction (un-normalised), keep CLS and registers, run the tail; top-1 agreement with the unmodified model and mean KL | target >= 85% agreement [verify: first number from the w1 run sets this] |
| Frequency histogram | log10 activation frequency per feature | reported (plot in writeup) |

## 7. Feature statistics and top examples

`livescope stats` runs the backbone + SAE (inference sparsity) on all Open Images val images with a licence that passes the filter, using the app's preprocessing (centre square, resize to 224) so examples match what the app sees.

Per feature it records: active patch count, image count, sum and sum of squares of activations, max, the 99th-percentile activation (from a per-feature reservoir of 4,096 samples) stored as `scale`, and the top 48 examples as (value, image id, patch index) with at most one patch per image (the image's strongest patch for that feature). Output: `stats.parquet` (one row per feature) and `top_examples.parquet`.

## 8. Labelling

### 8.1 Crops
For each example, the crop window is 6x6 patches (84 px in 224 space) centred on the patch and shifted to stay inside the square, cut from the original-resolution image. VLM crops are 128x128 with a 2 px red rectangle around the active patch; app thumbnails are 96x96 without the rectangle.

### 8.2 Label generation
- Model: Qwen3-VL-8B-Instruct, Apache-2.0 (https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct), via vLLM offline batch inference (supported: https://docs.vllm.ai/en/latest/models/supported_models.html), bf16, on the rented RTX 5090. Fallback: Qwen2.5-VL-7B-Instruct (Apache-2.0).
- Eligible features: not dead, not dense, at least 24 distinct example images.
- Input: one 512x384 grid of the top 12 crops (ranks 1-12) and this prompt:

```
You are labelling one feature of a vision model. The 12 image crops below are the
places where this feature is most active; the red box marks the exact spot.
Find what the red-boxed regions have in common. Prefer a concrete visual concept
(an object part, a material, a texture, a shape, a kind of scene element) over a
whole-image topic.
Reply with JSON only:
{"label": "<noun phrase, 1-4 words, lowercase>",
 "consistency": <1-5, how many crops clearly share it: 1 = none, 5 = all>}
```
- Decoding: temperature 0, max 48 tokens, JSON parsed strictly; one retry with a reminder on parse failure, then `labelSource = none`.

### 8.3 Held-out detection scoring (confidence)
Detection-style scoring as used for text SAE labels (https://arxiv.org/abs/2410.13928), adapted to images: the label is tested on crops the labeller never saw.
- Positives: 4 crops drawn from ranks 13-24 (held out). Negatives: 4 crops of random patches from random images where the feature is not active.
- The 8 crops are shuffled into a numbered 4x2 grid and the VLM is asked: "Which numbered crops show <label> inside the red box? Reply with JSON: {"matches": [numbers]}".
- Two trials with different shuffles and different held-out positives. `confidence` = mean balanced accuracy ((TPR + TNR) / 2) over the trials, in [0, 1].
- Shown label: `confidence >= 0.75` and `consistency >= 3`; otherwise the label is stored but hidden (S3 "Show unlabelled" reveals it). Thresholds are tentative and calibrated against the owner's review (8.4) [verify in w2-ml].

MobileCLIP was the original scorer but its weights are under a research-only Apple licence (https://raw.githubusercontent.com/apple/ml-mobileclip/main/LICENSE_MODELS); scoring with the same Apache-licensed VLM removes that dependency (ADR-008).

### 8.4 Owner review
- `livescope review build` writes a static HTML contact sheet (no server; the owner opens the file) with 50 random eligible features (seeded) and up to 30 demo candidates: per feature the label, confidence, the 12 top crops and 4 held-out crops.
- The owner fills `ml/review/review-<sae-id>.csv` with columns `feature_id, meaningful (y/n), label_correct (y/n), better_label`.
- `livescope review score` computes SC5 (share meaningful) and SC6 (share label correct) on the 50 random features, and the confidence threshold that best separates correct from incorrect labels.
- Demo features: chosen from features strongly active on the owner's demo scene photos; `better_label` overrides the VLM label (`labelSource = manual`).

### 8.5 Cost
Three VLM calls per eligible feature (1 label, 2 scoring), about 24k calls for 8,192 features; estimated 0.5-1.5 GPU hours on the 5090, under $2 at the observed vast.ai prices (details in spike C).

## 9. Causal offline evaluation (SC9)

`livescope causal` on 500 Open Images val images not used as crops: for each image, take the predicted class c, the feature f with the largest total activation mass among non-dense features, and a matched random feature g (section 8 of [05-app-runtime.md](05-app-runtime.md)); ablate each in the residual at layer 10 and run the tail. Report the share of images where the drop in c's logit from ablating f exceeds the drop from g, the median drops, and 10 example pairs for the writeup. Target >= 80% [verify].

## 10. Exported artefacts

A release set lives in `artifacts/<sae-id>/` (not in git; `sae-id` = first 12 hex digits of the SHA-256 of `sae.safetensors`):

| File | Format | Consumer |
|-|-|-|
| `sae.safetensors`, `config.json` | `W_enc`, `b_enc`, `W_dec`, `b_dec`, `theta`, `norm_mu`, `norm_c`; config with d_in, d_sae, groups, k, layer, backbone id | ml only |
| `metrics.json` | final eval metrics (section 6) and training summary | README, writeup |
| `LiveScopeEncoder.mlpackage`, `LiveScopeTopK.mlpackage`, `LiveScopeTail.mlpackage` | Core ML, see [04-model-contract.md](04-model-contract.md) | app |
| `FeatureCatalog/` | catalog bundle, see [04-model-contract.md](04-model-contract.md) section 4 | app |
| `causal.json`, `review score` output | SC9 and SC5/SC6 numbers | README, writeup |

`livescope bundle --check` validates the catalog against the contract and the size budget and fails the build if either is violated.
