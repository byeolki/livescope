# 03 ML pipeline

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Throughput and time estimates come from [spike-sae-throughput.md](../research/spike-sae-throughput.md) and [spike-labeling.md](../research/spike-labeling.md); conversion facts from [spike-coreml-export.md](../research/spike-coreml-export.md).

## 1. Backbone and read point

- Model: DINOv2 ViT-S/14 with 4 registers (`dinov2_vits14_reg` from `facebookresearch/dinov2` torch hub), Apache-2.0 code and weights (https://github.com/facebookresearch/dinov2). 12 blocks, width 384, patch 14.
- Input: 224x224 RGB, ImageNet mean (0.485, 0.456, 0.406) and std (0.229, 0.224, 0.225). Tokens: 261 in DINOv2's order: CLS, 4 registers, 256 patches (16x16, row-major from the top-left). The position embedding is interpolated once to the 16x16 grid at load time and stored as a constant; it is added to CLS and the patches before the registers are inserted (registers carry no position embedding), exactly as `prepare_tokens_with_masks` does ([04-model-contract.md](04-model-contract.md) section 2.1).
- Read point ("layer 10"): the residual stream output of the 10th of 12 blocks, `blocks[9]` in the DINOv2 code, before the final norm. Only the 256 patch tokens feed the SAE; CLS and registers pass through untouched (the causal tail needs them).
- Why layer 10 (ADR-003): late layers hold the most semantic patch features (saev, "Interpretable and Testable Vision Features via Sparse Autoencoders", arXiv 2502.06755 v2, reads the 11th of 12 layers of DINOv2 ViT-B/14, https://arxiv.org/html/2502.06755v2), and layer 10 still leaves two blocks for the downstream readout of the causal demo, so an ablation has to propagate through attention, not just a linear head. R1 trains layer 10 and a spare at layer 11; the layer is picked at the M1 gate on 12/5 from SC5, SC9 and SC12 for both (ADR-023).
- Readout head for the causal demo: the official DINOv2 ViT-S/14-reg ImageNet linear head with `layers=1`, whose input is concat(final-norm CLS, mean of final-norm patch tokens), 768 -> 1000 (https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py). The hub entry point `dinov2_vits14_reg_lc` defaults to `layers=4`, so `layers=1` must be passed explicitly (weights file `dinov2_vits14_reg4_linear_head.pth`, 3.1 MB). Chosen over the 4-layer head because that one also reads CLS tokens from blocks 8 and 9, which would force extra tail inputs (ADR-010).

## 2. Datasets

| Use | Dataset | Size | Licence | Why |
|-|-|-|-|-|
| SAE training activations | COCO 2017 `train2017` + `unlabeled2017` | 118,287 + 123,403 images, ~38 GB as zips | COCO terms (https://cocodataset.org/dataset/termsofuse.htm): "The COCO Consortium does not own the copyright of the images. Use of the images must abide by the Flickr Terms of Use." COCO 2017 has no per-image licence field we rely on. Annotations (unused) CC BY 4.0. No COCO image is redistributed, shown in the app or committed. | Scene-centric photos (rooms, streets, tables, people with objects) match what a phone camera sees far better than object-centred ImageNet; two direct zip downloads, no gating. |
| Held-out training eval | 2,000 images removed from `train2017` by seeded id hash | 512k patch tokens, stored once as a single fp16 `.npy` (393 MB) | as above | Reconstruction metrics on the training distribution; SC4's dead fraction is measured here. |
| Early stats and crops (R1) | Open Images V7 `validation`, seeded 5,500-image subset of CC BY 2.0 images (5,000 for stats and crops, 500 for SC9) | ~5,500 images [verify download size; expected 1-2 GB] | as next row | Lets SC5, SC9 and SC12 be measured on 12/4-12/5 for both layers, and gives the interim catalog real thumbnails (ADR-023). |
| Feature statistics, example crops, labels (R2) | Open Images V7 `validation`, all images whose licence passes the filter | up to 41,620 images (https://storage.googleapis.com/openimages/web/factsfigures_v7.html) [verify download size] | Images listed as CC BY 2.0, with per-image `Author`, `AuthorProfileURL`, `OriginalURL`, `License` in the image-info CSV (https://storage.googleapis.com/openimages/web/download_v7.html). Google adds: "we make no representations or warranties regarding the license status of each image and you should verify the license for each image yourself." | Crops are shown publicly in the app; CC BY 2.0 allows that with attribution, and the CSV gives us the author for every crop. A different dataset from training also shows features generalise. |
| App sample photos, demo scenes, fixtures | The owner's own photos: 6-12 rough phone photos of the intended demo scenes by 12/2, optional re-shoot by 12/13 (ADR-037) | 6-12 | owner's | No licence question. Used for parity tests, sample mode, the R1 early look and causal scene selection. 3-4 of them are committed in week 1 (resized to 1024 px, EXIF stripped) with the owner's hand-checked ImageNet class as named-top-1 fixtures in `ml/tests/fixtures/owner-photos/` (ADR-040). Until they arrive, generated fixtures, and the named-top-1 tests skip with a visible reason. |

Deviation in R1 (2026-11-29): `unlabeled2017` was not used, so the SAEs were trained on `train2017` only (118,287 images, about 13 epochs at 128 patches per view for 200M tokens), and `train2017.zip` came from the Hugging Face mirror `pcuenq/coco-2017-mirror` because the official server gave 5-7 MB/s to the rental's region; the byte size matched the official file, the MD5 was not checked [verify before the writeup]. SC4 passed regardless (EV_8192 0.820 / 0.835).

Rejected (ADR-004): ImageNet-1k (gated, terms allow only non-commercial research and educational use and are silent on redistributing derived artefacts and images, https://huggingface.co/datasets/ILSVRC/imagenet-1k; 167 GB; object-centred); SA-1B (research-only licence, https://ai.meta.com/datasets/segment-anything/); LAION (provenance); COCO images as crops (no per-image licence to filter on). Open Images train for SAE training was rejected for size and download time on a rented box; it is the fallback if COCO features look too narrow.

Every Open Images image used for a crop must have `License` equal to the CC BY 2.0 URL in the CSV; others are skipped. `attributions.json` (section 11) lists author, original URL and licence for each bundled crop, and the README and About carry Google's no-warranty sentence (ADR-035). Fallback if Open Images cannot be used (RISK-11): crops come only from the owner's own photos, 2 per feature.

## 3. Activation streaming and sampling

Activations are produced on the fly on the GPU and never written to disk for the main run (ADR-005): storing 200M tokens x 384 x fp16 would take ~150 GB, while the 5090 recomputes them faster than JPEG decoding can feed it (spike B).

- Views: each epoch visits every training image once in a seeded random order. One view per visit: `RandomResizedCrop(224, scale=(0.35, 1.0), ratio=(3/4, 4/3))`, horizontal flip p=0.5, no colour jitter. Each epoch uses fresh augmentation.
- Patch sampling: 128 of the 256 patch tokens per view, sampled uniformly without replacement (halves correlation between neighbouring tokens at the same cost).
- Shuffle buffer: a GPU ring buffer of 4M tokens (~31k views, 3.1 GB fp16). Each training batch draws 4,096 tokens uniformly from it; the producer refills it so every token is used about once.
- Normalisation (fitted once on 1M tokens before training, stored in the checkpoint): mean vector `mu` (384) and scalar `c = sqrt(384) / mean(||x - mu||)`, so the SAE sees `x_n = c * (x - mu)` with mean norm `sqrt(384)` (the mean squared norm is slightly above 384, by the variance of the norm). The export folds `mu` and `c` into the graph.
- Data loading: 16 CPU worker processes decode JPEG and resize (pillow-simd or torchvision.io decode on CPU); the rented box must have >= 16 vCPUs, since spike B measured ~795 images/s per M4 Pro core and assumes ~250-400 per cloud vCPU [verify on the rented host in the first minutes].
- Token budget: 200M training tokens (~6.5 epochs of 30.6M tokens) (ADR-006). The only documented DINOv2 SAE budget found is ~100M patch tokens (saev); 200M gives margin for the larger dictionary.

## 4. SAE architecture

Matryoshka BatchTopK SAE (ADR-002).

- Shapes: `W_enc` [384, 8192], `b_enc` [8192], `W_dec` [8192, 384] with unit-norm rows, `b_dec` [384].
- Encode: `pre = (x_n - b_dec) @ W_enc + b_enc`; `a = ReLU(pre)`.
- Training sparsity (BatchTopK, https://arxiv.org/html/2412.06410): across a batch of B tokens, keep the B*k largest entries of `a` (k = 32), zero the rest. The number of active features varies per token, averaging 32.
- Inference sparsity: `z = a * (a > theta)`, one global threshold `theta` = the mean over the last 2,000 training steps of each batch's smallest kept activation (the BatchTopK paper's rule). Expected mean L0 about 32; measured and reported.
- Matryoshka groups: nested prefixes m in {512, 2048, 8192} (groups G0 = features 0-511, G1 = 512-2047, G2 = 2048-8191). By analogy with the paper's five nested prefixes M = {2048, 6144, 14336, 30720, 65536} at 65,536 latents (https://arxiv.org/html/2503.17547, section 4.3), scaled down and reduced to three levels so each is a distinct UI step.
- Decode with prefix m: `xhat_m = z[:, :m] @ W_dec[:m] + b_dec`.

## 5. Training

- Loss: `L = mean over m of ||x_n - xhat_m||^2 / ||x_n - mean(x_n)||^2` (normalised MSE per prefix, averaged over the 3 prefixes) `+ (1/32) * L_aux`.
- Aux-k loss for dead features: residual `e = x_n - xhat_8192`; take the top `k_aux = 512` pre-activations among features that did not fire in the last 5M tokens, decode them without `b_dec`, `L_aux = ||e - ehat||^2 / ||e||^2`. Skipped when no feature is dead. The 5M window is deliberately stricter than spike B's 10M (it revives features sooner); the gate's dead definition is separate (section 6).
- Optimiser: Adam (beta 0.9, 0.999), lr 2e-4 (deliberately below spike B's 3e-4, which only measured speed), 1,000 warmup steps, constant, linear decay to 0 over the last 20% of steps; gradient clipping at 1.0; batch 4,096 tokens; 48,828 steps for 200M tokens.
- Decoder constraint: after each step renormalise `W_dec` rows to unit norm; before the step remove the gradient component parallel to each row.
- Initialisation: `W_dec` rows random unit vectors, `W_enc = W_dec^T`, `b_enc = 0`, `b_dec = 0` (the data mean is already removed).
- Precision: bf16 autocast for the backbone forward, fp32 master weights and fp32 SAE matmuls with TF32 enabled. BatchTopK uses exact `torch.topk` on CUDA; time it in the first 2 minutes [verify].
- Logging: every 500 steps append to `metrics.jsonl`: step, tokens, loss terms, normalised MSE per prefix, L0 total and per group, dead fraction total and per group, theta estimate, tokens/s, GPU memory.
- Checkpointing (ADR-034): model-only checkpoints (SAE weights, `theta` estimate, normalisation) every 2,500 steps and at the end, keep the last 3. A run is 11-30 minutes (spike B), so a preempted run is simply restarted; there is no optimiser or loader-position resume.
- Time budget: <= 8 h on one RTX 5090 (gate SC4). Spike B: ~57 MFLOP per token per step, so 200M tokens take an estimated 11-30 min including a 3-5x slack factor; extraction runs at an estimated 3k-6k images/s and is paced by JPEG decoding.
- Layers trained in R1: layer 10 and the spare layer 11 (ADR-020). If the 12/2 stub device check fails SC1 (RISK-1 in [10-risks.md](10-risks.md)), R1 trains layers 9, 10 and 11, and at input 196 if the 196 stub passed on the device that day (ADR-039); a third SAE adds 11-30 minutes.
- Where things run: the rental trains, evaluates on PyTorch, computes stats, crops, SC9 and SC12, and copies back `sae.safetensors`, `config.json`, `metrics.json`, `causal.json`, `zoom.json`, `stats.parquet`, `top_examples.parquet` and the rendered crops. Core ML export, parity, compute-plan checks, `demo-image`, review sheets and the interim bundle run on the Mac afterwards, because Core ML prediction and `MLComputePlan` need macOS.

## 6. Metrics

Computed by `livescope eval` on (a) the 2,000 held-out COCO images, all 256 patches (512k tokens), and (b) 2,000 images of the Open Images R1 subset:

| Metric | Definition | Gate or target |
|-|-|-|
| Explained variance `EV_m` | `1 - sum ||x_n - xhat_m||^2 / sum ||x_n - mean(x_n)||^2` for m = 512, 2048, 8192, inference sparsity | EV_8192 >= 0.75 (SC4 gate); EV_512 and EV_2048 reported next to SC12 |
| L0 | mean active features per token, total and per group | reported; expected ~32 |
| Per-group active count | active features per patch in each group: p50, p95, max | reported; sizes the top-k slots |
| Slot overflow | per group: share of patches whose active count exceeds the group's slots, and share of the group's activation mass outside the slots | reported; > 5% mass outside triggers a slot resize and contract 2 (RISK-18) |
| Dead fraction | features that never fired in the training-time tracker over the last 10M tokens and have zero activations on the 512k held-out COCO tokens | < 10% (SC4 gate), per group reported; the Open Images number from `stats` is informational, with its real token count read from the run |
| Dense fraction | features active on > 15% of patches | reported; dense features are hidden from the rail |
| Classifier agreement (SC13) | replace the 256 patch tokens at the read layer with the SAE reconstruction (un-normalised), keep CLS and registers, run the tail; top-1 agreement with the unmodified model and mean KL | reported, target >= 85%; carried into results and writeup as part of the causal credibility argument |
| Frequency histogram | log10 activation frequency per feature | reported (plot in writeup) |

## 7. Feature statistics and top examples

`livescope stats` runs the backbone + SAE (inference sparsity) on Open Images images whose licence passes the filter, using the app's preprocessing (centre square, resize to 224) so examples match what the app sees. In R1 it runs on the 5,000-image subset for both layers; in R2 on the full validation set for the chosen layer.

Per feature it records: active patch count, image count, sum and sum of squares of activations, max, the 99th-percentile activation (from a per-feature reservoir of 4,096 samples) stored as `scale`, and the top 48 examples as (value, image id, patch index) with at most one patch per image (the image's strongest patch for that feature). Output: `stats.parquet` (one row per feature) and `top_examples.parquet`. With 5,000 images, rare features have fewer than 48 examples; that only limits the interim catalog.

## 8. Labelling

### 8.1 Crops
For each example, the crop window is 6x6 patches (84 px in 224 space) centred on the patch and shifted to stay inside the square, cut from the original-resolution image. VLM crops are 128x128 with a 2 px red rectangle around the active patch; app thumbnails are 80x80 at JPEG quality 60, without the rectangle (ADR-032). For G0 and G1 features (coarse and mid), the labeller also gets 4 full images (224x224 view) with the feature's activation mask outlined, so whole-object features get object labels rather than texture labels.

### 8.2 Label generation
- Model: Qwen3-VL-8B-Instruct, Apache-2.0, 8.77B parameters, 17.5 GB in bf16 (https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct), via vLLM offline batch inference (supported: https://docs.vllm.ai/en/latest/models/supported_models.html), on the rented RTX 5090 in R2. Fallback: Qwen2.5-VL-7B-Instruct (Apache-2.0).
- Eligible features: not dead, not dense, at least 28 distinct example images (12 for labelling + 16 held-out positives).
- Input: one 512x384 grid of the top 12 crops (ranks 1-12), plus for G0/G1 a 2x2 grid of the 4 outlined full images, and this prompt (the bracketed sentence only when the full images are included):

```
You are labelling one feature of a vision model. The 12 image crops below are the
places where this feature is most active; the red box marks the exact spot.
[The second image shows 4 whole photos with the active region outlined.]
Find what the red-boxed regions have in common. Prefer a concrete visual concept
(an object or object part, a material, a texture, a shape, a kind of scene element)
over a whole-image topic.
Reply with JSON only:
{"label": "<noun phrase, 1-4 words, lowercase>",
 "consistency": <1-5, how many crops clearly share it: 1 = none, 5 = all>}
```
- Decoding: temperature 0, max 48 tokens, JSON parsed strictly; one retry with a reminder on parse failure, then `labelSource = none`.

### 8.3 Held-out detection scoring (confidence)
Detection-style scoring as used for text SAE labels (https://arxiv.org/abs/2410.13928), adapted to images: the label is tested on crops the labeller never saw, against negatives that look similar (ADR-033).
- Per trial 16 crops: 8 positives drawn from ranks 13-28 (held out; the two trials use disjoint halves) and 8 negatives, of which 4 are hard (top-ranked crops of other features in the same Matryoshka group, chosen at random) and 4 easy (random patches from random images where the feature is not active).
- The 16 crops are shuffled into a 4x4 grid with the numbers 1-16 drawn on the crops, and the VLM is asked: "Which numbered crops show <label> inside the red box? Reply with JSON: {"matches": [numbers]}".
- Two trials with different shuffles. `confidence` = mean balanced accuracy ((TPR + TNR) / 2) over the trials. With 8 + 8 crops per trial, one trial's balanced accuracy is a multiple of 1/16 and the two-trial mean a multiple of 1/32, so thresholds and UI copy are chosen from that grid (0.75 = 24/32, 0.875 = 28/32, 0.9375 = 30/32).
- Shown label: `confidence >= 0.75` and `consistency >= 3`; otherwise the label is stored but hidden (S3 "Show unlabelled" reveals it). The threshold is calibrated in w2-ml against SC6b (section 8.4): the lowest grid value at which shown labels in the review sample are >= 85% correct.

MobileCLIP was the original scorer but its weights are under a research-only Apple licence (https://raw.githubusercontent.com/apple/ml-mobileclip/main/LICENSE_MODELS); scoring with the same Apache-licensed VLM removes that dependency (ADR-008).

### 8.4 Owner review
Two passes, both static HTML contact sheets written by `livescope review build` (no server; the owner opens the file):
- M1 (12/5), unlabelled, for each trained layer: 50 features sampled uniformly (seeded) from the non-dead features with at least 12 distinct example images in the 5,000-image subset, each with its 12 top crops; the report states per layer how many non-dead features fell below that floor, so rare features are neither judged on too few crops nor silently ignored. The owner marks `meaningful (y/n)`. This gives SC5 per layer and feeds the layer choice.
- M2 (12/10), labelled, for the chosen layer: 50 uniformly sampled eligible features, 25 sampled in proportion to firing frequency (what users actually see), and up to 30 demo candidates; per feature the label, confidence, 12 top crops and 4 held-out crops. Columns `feature_id, meaningful (y/n), label_correct (y/n), better_label`.
- `livescope review score`: SC5 (share meaningful, uniform sample), SC6 (share label correct, uniform sample), SC6b (share correct among features with a shown label, across all three samples) and the calibrated confidence threshold.
- Demo features: chosen from features strongly active on the owner's demo-scene photos; `better_label` overrides the VLM label (`labelSource = manual`).

### 8.5 Cost
Basis shared with spike C: ~7,000 eligible features (8,192 is the upper bound), 3 VLM calls each (1 label, 2 scoring), about 21,000 calls. The 16-crop scoring grids and the extra full-image grid for G0/G1 raise input tokens to about 8.2M (spike C addendum); estimated 0.7-2 GPU hours on the 5090, under $2.50 at observed vast.ai prices, inside rental R2.

## 9. Causal offline evaluation (SC9, SC9b)

`livescope causal`, mechanism in [06-causal-demo.md](06-causal-demo.md):
- SC9 (both layers, no labels needed; rule changed 2026-11-29, ADR-047): 500 Open Images images not used for stats. For each image: predicted class c; f = the active non-dense feature with the largest attribution to c, `sum_p z_pf * (d_f . grad_{x_p} p_c)` (activation x gradient of the predicted class's probability, one backward pass through the tail); ~~f = the non-dense feature with the largest total activation mass~~ (R1 rule, replaced: it picked a broad G0 feature in about 90% of images); control g matched on total mass and on active-patch count (each within 0.5x-2x of f's, nearest on mass); if no g qualifies, the random-direction control. Ablate f and the control with full `z` columns at the read layer and run the tail.
- SC9b (R2, chosen layer, with labels): for each image, among active features with shown labels, the VLM judges (text only) whether each label is related to c's class name. Compare a related feature against a matched unrelated labelled feature, and repeat for the 30 owner-curated demo features.
- `causal.json` reports: control-available rate (matched feature vs random-direction fallback), median and distribution of the drop in c's probability for f and for the control, top-1 flip rates, the share of images where f's drop exceeds the control's, the mass and active-patch distributions of f and g (to show they were matched on both), the same for SC9b and for the demo features, and 10 example pairs for the writeup.
- Targets: SC9 share >= 80% and median probability drop of f exceeding the control's by >= 0.05 [verify after R1]; SC9b share >= 70% [verify after R2]. The writeup reports effect sizes with their distribution, not only the win rate.

## 10. Zoom check (SC12)

`livescope zoom-check` on 200 images of the R1 subset, for both layers, using a Python port of the app's rail rule ([05-app-runtime.md](05-app-runtime.md) section 5, single frame, no EMA) and Map rule:
- Map change: median share of covered patches whose dominant rail feature differs between Coarse and Fine; target >= 30%.
- Fine-only coverage: median share of patches where a G2 feature in a reserved rail slot is the Map's dominant feature at Fine; target >= 10%.
- Eligibility at M1 is the interim one (every non-dead, non-dense feature, as the app does with an interim catalog). w2-ml T7 re-runs `zoom-check` restricted to `labelShown` features once the threshold is calibrated, since SC12 on all features need not hold for the shown ones.
- Reported alongside: EV_512 / EV_2048 / EV_8192, and the Jaccard between Coarse and Fine top-5 under pure score ranking (no reservation), which shows how far the dictionary itself diverges.
- `livescope demo-image` at all three levels on 5 owner photos for the M1 review.

## 11. Exported artefacts

A release set lives in `artifacts/<sae-id>/` (not in git; `sae-id` = first 12 hex digits of the SHA-256 of `sae.safetensors`):

| File | Format | Consumer |
|-|-|-|
| `sae.safetensors`, `config.json` | `W_enc`, `b_enc`, `W_dec`, `b_dec`, `theta`, `norm_mu`, `norm_c`; config with d_in, d_sae, groups, slots, k, layer, backbone id | ml only |
| `metrics.json` | section 6 metrics and training summary | README, writeup |
| `LiveScopeEncoder.mlpackage`, `LiveScopeTopK.mlpackage`, `LiveScopeTail.mlpackage` | Core ML, see [04-model-contract.md](04-model-contract.md) | app |
| `FeatureCatalog/` | catalog bundle, see [04-model-contract.md](04-model-contract.md) section 4 (interim in w1, labelled in w2) | app |
| `causal.json`, `zoom.json`, `review score` output | SC9, SC9b, SC12, SC5, SC6, SC6b numbers | README, writeup |

`livescope bundle --check` validates the catalog against the contract, the per-tier thumbnail counts, the size ceiling and the named top-1 of the committed owner fixture photos (skipped with a visible reason until they exist, ADR-040), and fails the build if any is violated. `livescope gallery` renders `docs/gallery/` from the release set and the owner's sample photos ([08-demo-and-writeup.md](08-demo-and-writeup.md) section 3).
