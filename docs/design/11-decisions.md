# 11 Decision log

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). ADR style: each decision has a date, status, the decision, the reason and the rejected options. Reversals are struck through with the date, never deleted. "Tentative" means decided by the conductor and reviewed; "accepted" means confirmed by the owner. The review rounds of 2026-11-28 (reports in `docs/reviews/`) produced ADR-021 to ADR-042; the owner accepted the reviewers' recommended options for all of them.

### ADR-001 Backbone: DINOv2 ViT-S/14 with registers at 224
- 2026-11-28, tentative.
- Decision: `dinov2_vits14_reg`, 224x224 input, 256 patch tokens.
- Reason: strongest patch-level features among small ViTs, uniform patch tokens (needed for per-patch SAE), Apache-2.0, and Apple ships a Core ML model built on DINOv2-S (Depth Anything V2 Small, 24.8M parameters, 31-34 ms on iPhone 12/15 Pro Max ANE at 518x396, https://huggingface.co/apple/coreml-depth-anything-v2-small); at 224 we process ~4.6x fewer tokens.
- Rejected: MobileCLIP/FastViT (hybrid conv, no uniform patch tokens; research-only weights), CLIP B/16 (noisy patch maps, 4x the FLOPs), SigLIP (too heavy). 308 input: kept as a latency experiment only.

### ADR-002 SAE: Matryoshka BatchTopK, 384 -> 8,192, k = 32, groups 512/2,048/8,192
- 2026-11-28, tentative.
- Reason: BatchTopK fixes average sparsity without an L1 coefficient sweep (https://arxiv.org/html/2412.06410); Matryoshka prefixes give the zoom feature for free and reduce feature absorption (https://arxiv.org/html/2503.17547, which uses the five nested prefixes M = {2048, 6144, 14336, 30720, 65536} at 65,536 latents; our three prefixes are chosen by analogy). 8,192 (21x) keeps the encoder at 3.1M parameters, cheap on device.
- Rejected: ReLU + L1 as in saev ("Interpretable and Testable Vision Features via Sparse Autoencoders", arXiv 2502.06755 v2: L0 = 728.7 on DINOv2 ViT-B/14, too dense to show, https://arxiv.org/html/2502.06755v2); 16k-32k dictionaries (larger catalog and encoder, more dead features with our token budget); separate SAEs per level (zoom would not be one model).

### ADR-003 Read point: output of block 10 of 12
- 2026-11-28, tentative. Reason and fallback in [03-ml-pipeline.md](03-ml-pipeline.md) section 1. Rejected: layer 12 (no downstream blocks for the causal demo), multiple layers in the app (cut). Layer 11 is trained alongside as the spare (ADR-020) and the final choice is made at M1 from measured SC5, SC9 and SC12 (ADR-023).

### ADR-004 Datasets: COCO 2017 for training, Open Images V7 val for crops
- 2026-11-28, tentative. Reason and rejected options in [03-ml-pipeline.md](03-ml-pipeline.md) section 2. ~~ImageNet-1k for training (11/28 design v0.1)~~ replaced 2026-11-28: gated, non-commercial research terms silent on derived artefacts, object-centred domain.

### ADR-005 Stream activations on the GPU instead of storing them
- 2026-11-28, tentative. Reason: 200M tokens would need ~150 GB on disk, while the 5090 extracts an estimated 3k-6k images/s (spike B), so recomputing is cheaper than storing; the pace is set by JPEG decoding on >= 16 vCPUs. A fixed 512k-token eval set is stored as one `.npy` for reproducible metrics. Spike B's option (a), storing 64 patches per image once for fast reruns, is allowed in the rental's NVMe if a retrain is needed.

### ADR-006 Token budget 200M
- 2026-11-28, tentative. Reason: 2x the only documented DINOv2 SAE budget (~100M, saev). Spike B puts 200M tokens at 11-30 min on a 5090 including slack, so the budget is limited by data diversity, not GPU time; up to 500M is the RISK-4 fallback inside the same rental.

### ADR-007 Causal readout: DINOv2's own ImageNet linear head after the remaining blocks
- 2026-11-28, tentative. Reason: the readout must be computation we did not fit to our features; see [06-causal-demo.md](06-causal-demo.md).

### ADR-008 Label scoring with the same VLM (held-out detection), no MobileCLIP
- 2026-11-28, tentative. Reason: MobileCLIP weights are under Apple's research-only model terms (https://raw.githubusercontent.com/apple/ml-mobileclip/main/LICENSE_MODELS), and detection on held-out crops tests the label directly rather than an embedding similarity. ~~MobileCLIP cross-scoring (design v0.1)~~ replaced 2026-11-28.

### ADR-009 Stabilisation: time-based EMA + rail hysteresis
- 2026-11-28, tentative. Parameters in [05-app-runtime.md](05-app-runtime.md) section 5; tuned in w3-app against SC7/SC8 using HUD counters. ~~Three user presets Off / Normal / Strong~~ replaced 2026-11-28 by one tuned preset plus Off in debug builds (ADR-034).

### ADR-010 Linear head with layers = 1
- 2026-11-28, tentative. Reason: input is concat(CLS, mean patch) of the final layer only, so the tail needs just the residual; the 4-layer head also reads block 8 and 9 CLS tokens (https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py).

### ADR-011 Minimum OS: iOS 17 / macOS 14
- 2026-11-28, tentative. Reason: `videoRotationAngle`, async Core ML prediction, Swift 6 toolchain. Spike A: the iOS 18 target (fused attention op) made the tail ~10% faster (1.68 -> 1.52 ms) and left the encoder unchanged, so it is not worth raising the minimum OS.

### ADR-012 English-only UI
- 2026-11-28, tentative. Reason: international judges; one language halves copy and snapshot work.

### ADR-013 No third-party Swift packages
- 2026-11-28, tentative. Reason: new dependencies are on the escalate list, and everything needed (camera, Core ML, Metal, Accelerate, snapshot via `ImageRenderer` with the offscreen frame renderer of ADR-031) is in the SDK.

### ADR-014 Per-group top-k slots 8/8/16 (superseded by ADR-046)
- 2026-11-28, tentative and provisional: R1 measures per-group active counts and overflow mass; if any group's overflow mass exceeds 5%, slots are resized to the measured p95 and the conductor issues contract 2 before w2-app uses the real catalog (accepted by the owner, 2026-11-28 review round). Slots are used for ranking only; exact work reads `z` columns (ADR-024). Reason: the level filter becomes a slot range with no re-ranking, and coarse features cannot be crowded out of the output by fine ones. Spike A: free in the split layout (CPU top-k 1.15 ms either way); on the ANE it would have cost +0.4 to +2.4 ms. Ids are emitted group-local per group (`indices_g0/1/2`) because an int concat in-graph moves the whole model off the ANE.

### ADR-015 Draw the analysed frame in Metal rather than use a preview layer
- 2026-11-28, tentative. Reason: the overlay always matches the pixels it describes; costs display latency equal to inference time ([05-app-runtime.md](05-app-runtime.md) section 4). One explicit exception: the last step of the latency ladder (every second frame) draws every camera frame under the last overlay.

### ADR-016 Inspector freezes the frame
- 2026-11-28, tentative. Reason: the features listed must be the features of the image on screen; a live list under a moving camera cannot be read. Extended by ADR-024: S5 opened from the inspector computes on the same frozen frame.

### ADR-017 Two standing workers by area, conductor owns repo-wide files
- 2026-11-28, accepted (owner, CLAUDE.md d3bacc1).

### ADR-018 Split the head: ANE encoder + CPU top-k model
- 2026-11-28, tentative, from spike A. ~~One fused Core ML package with in-graph top-k (design v0.1)~~ replaced 2026-11-28.
- Decision: `LiveScopeEncoder` (backbone to block 10 + SAE encoder, outputs `z`, `featureMax`, `residual`; `featureSum` and `featureCount` added by ADR-038) on the ANE, then `LiveScopeTopK` (grouped top-k) on the CPU.
- Reason: measured on the M4 Pro ANE, the fused head took 16.5 ms p50, of which top-k and the int32 index outputs took ~13 ms; the split pair took 5.5 ms p50 with identical outputs. The "too large per frame" worry about `z` (4 MB) applies to copying it into Swift, not to handing it between two Core ML models (~1 ms in spike A).
- Rejected: fp16 feature ids (inexact above 2048); in-graph int concat (whole model leaves the ANE); Swift top-k (numpy reference 5.4 ms; kept as the RISK-2 fallback).

### ADR-019 Fixed compute units per model; no GPU for top-k
- 2026-11-28, tentative, from spike A. Encoder and tail `.cpuAndNeuralEngine`, top-k `.cpuOnly`. Reason: on `.cpuAndGPU` a fused top-32 returned wrong top-k (overlap 0.51), and GPU timings swung 2-3x while the GPU was shared with the display.

### ADR-020 Train a layer-11 SAE in R1 as a spare
- 2026-11-28, tentative, from spike B. Reason: 200M tokens of SAE training is minutes of GPU time (11-30 min with a 3-5x slack factor), so a second SAE at layer 11 costs well under an hour of R1 and removes the R3 rental from the RISK-5 fallback path. Layer 11 adds no device latency worth noting (spike A: ~0.3 ms per block). ~~If the 12/2 stub device check fails SC1, R1 trains layers 9 and 10 instead~~ replaced 2026-11-28 by ADR-039: on a failure R1 trains layers 9, 10 and 11, keeping the spare.

### ADR-021 Hackathon rules from the official Devpost page
- 2026-11-28, accepted (owner). Source: https://arbiter-hacks-v1.devpost.com/. Deadline 2026-12-21 14:00 KST; criteria Technical Execution 35, Innovation & Originality 25, Completeness & Polish 25, Presentation & Demo Clarity 15; video 2-3 min on YouTube or Vimeo; public repo; writeup "what it does, how you built it, what you'd do next". The rules say nothing about build-period start, pre-existing work or release assets: our build start is the first commit (2026-11-28), a GitHub Release asset for models and catalog is fine, and the README states the attribution of datasets and pretrained weights. ~~Third-party aggregator page with a 15 Nov window~~ removed 2026-11-28; open question 1 and RISK-15 closed.

### ADR-022 Mac distribution: unsigned zip; iPhone reinstall before capture
- 2026-11-28, accepted (owner). This Mac has only an "Apple Development" identity and no "Developer ID Application" certificate, so the Mac build cannot be notarised. It ships as an unsigned zip with README instructions (right-click > Open, or `xattr -dr com.apple.quarantine`). Because development provisioning can expire after 7 days, the iPhone build is reinstalled on 12/17 before the 12/18 capture. Rejected: notarisation (no certificate), TestFlight (beta review, invitations).

### ADR-023 Early validation in R1; layer chosen at M1
- 2026-11-28, accepted (owner). R1 trains two layers, then measures SC5 (unlabelled contact sheets), SC9 (causal), SC12 (zoom), SC13 and slot overflow for both, on a 5,500-image Open Images subset; the layer is chosen at the 12/5 gate and an interim real catalog reaches the app on 12/6. `data/openimages.py`, minimal `stats`, `crops`, `review build`, `causal` and `zoom-check` move into w1-ml. Reason: every never-cut claim gets measured as soon as its inputs exist, a week earlier than in v1.0-draft, and the app stops building against a random stub after 12/6. Rejected: first measuring SC9 and SC5 in R2 (12/8-12/10).

### ADR-024 Exact Spotlight and ablation from `z` columns; causal view on the frozen frame
- 2026-11-28, accepted (owner). The app reads single feature columns of `z` (256 values at stride 8192) for the Spotlight heatmap, rail overlays, the ablated feature and the control; a frozen frame keeps its `z`. S5 opened from the inspector computes once on the frozen frame and offers "Go live"; live mode pins the class rows for >= 1 s and smooths probabilities (250 ms). ~~Ablation and Spotlight from the truncated top-k slots~~ replaced 2026-11-28: inexact wherever a feature is active outside its group's slots.

### ADR-025 Causal control matched on mass and spread, never empty; SC9 as effect size; SC9b
- 2026-11-28, accepted (owner). Control = active feature within 0.5x-2x of f's mass and active-patch count (nearest on mass), else a random direction of the same length with f's coefficients. SC9 reports effect sizes and distributions (median drop margin >= 0.05, share >= 80%); SC9b tests labelled features related to the predicted class against matched unrelated ones. ~~Mass-only matching with "No comparable feature" rows; SC9 as a win rate only~~ replaced 2026-11-28.

### ADR-026 Matryoshka zoom has a criterion, a check and reserved rail slots
- 2026-11-28, accepted (owner). SC12 (Map change >= 30%, Fine-only coverage >= 10%, EV per level) measured by `zoom-check` at M1; RISK-17 with the "Detail" exclusive-band fallback; at Mid and Fine 3 of 5 rail slots are reserved for the newest group; coarse features get full-image outlines in the labelling prompt.

### ADR-027 Mac target = the phone layout in a window, from w1
- 2026-11-28, accepted (owner). Built in w1-app with the same screens, webcam (mirrored display), sample photos. ~~Bespoke sidebar layout, Settings scene, camera picker and still-image input on 12/15~~ moved to the already-cut list 2026-11-28.

### ADR-028 Video: skeleton in week 2, cold open on the ablation, optional voice-over; README gallery
- 2026-11-28, accepted (owner). A short-lived worker builds the Remotion skeleton 12/9-12/12 (plan w2-video); rehearsal captures on 12/11 and 12/16; the video opens with the ablation result; captions plus an optional owner voice-over decided at the 12/16 rehearsal; `docs/gallery/` generated by `livescope gallery` for judges who run nothing.

### ADR-029 Day-sized cut tiers
- 2026-11-28, accepted (owner). Tiers A, B, C with effort estimates in [09-schedule.md](09-schedule.md) section 4; a slip of more than a day cuts a whole tier. Untouchable: live overlay, tap inspector, causal demo, zoom, video. ~~Seven hour-sized cut items~~ replaced 2026-11-28.

### ADR-030 Visual-direction checkpoint in w1-app
- 2026-11-28, accepted (owner). Before any w2 screen work: tokens (type scale, spacing, the 5-hue Map palette, chip and rail metrics, overlay colour map) and composed light/dark stills of S1 `live` and S2 on iPhone and Mac, following the owner's global taste-pass rules (house-style, then the Apple UI skills), reviewed by the owner on 12/2 with screenshots. w2-app screens use only the approved tokens.

### ADR-031 Snapshots through an offscreen frame renderer; one reference folder
- 2026-11-28, accepted (owner). `ImageRenderer` cannot rasterise the `MTKView`, so snapshot builds host an `Image` produced by a protocol-backed offscreen renderer running the same shaders; sheet content views are rendered directly; references live in `app/Packages/LiveScopeKit/Tests/__Snapshots__/`; a `-livescopeState` launch argument enables composed simulator screenshots.

### ADR-032 Thumbnails 80 px, quality 60, 4 per shown label and 2 otherwise
- 2026-11-28, accepted (owner). ~35 MB estimated; a fixed step-down ladder applies if measured sizes exceed the ceiling. S2 shows up to 2 crops, S4 and S5 up to 4. ~~96 px, 6 per shown label, S4 "up to 12"~~ replaced 2026-11-28: the budget did not close.

### ADR-033 Label scoring with hard negatives, 8 + 8 per trial; SC6b
- 2026-11-28, accepted (owner). Half the negatives are top crops of other features in the same group; confidence lives on a 1/32 grid; SC6b (shown labels >= 85% correct) calibrates the threshold; the review samples uniformly, frequency-weighted and the demo candidates. ~~4 + 4 crops with random negatives~~ replaced 2026-11-28: saturated TNR and a 17-value grid.

### ADR-034 Simplifications
- 2026-11-28, accepted (owner). Model-only periodic checkpoints instead of bit-identical resume; one `.npy` eval set instead of sharded extraction; HUD counters instead of log export; one tuned stabiliser preset plus Off in debug; photo credits as a list in About and README instead of per-crop long-press (`attributions.json` stays). Reason: each protected or exposed something the measured facts did not need, worth ~1.5-2 agent-days.

### ADR-035 Open Images caveat and owner-photo fallback for crops
- 2026-11-28, accepted (owner). Crops ship with per-image attribution, and README and About carry Google's sentence that it makes no representations or warranties about each image's licence status. If Open Images cannot be used, crops come from the owner's own photos (2 per feature); COCO is not a fallback because it has no per-image licence field.

### ADR-036 `classes.json` from a pinned source
- 2026-11-28, tentative. Sorted-WNID ILSVRC2012 order with first lemmas from the devkit mapping, generated in `bundle.py`, checked by a named top-1 test on fixture photos. Reason: the order is load-bearing and invisible to logit-level parity tests.

### ADR-037 Owner's rough demo-scene photos by 12/2
- 2026-11-28, accepted (owner action). 6-12 quick phone photos of the intended demo scenes by 12/2, used for parity tests, sample mode, the R1 early look and causal scene selection; generated fixtures until then; the 12/13 shoot becomes an optional re-shoot.

### ADR-038 `featureSum` and `featureCount` encoder outputs in contract v1
- 2026-11-28, accepted (owner, round-2 review). The encoder also outputs per-feature sum of `z` and count of active patches over the patches ([1, 8192] fp16 each; counts <= 256 are exact). Reason: the app's matched control needs mass and active-patch count for every active feature; reading them from the top-k slots would reintroduce the truncation ADR-024 removed, and scanning all of `z` contradicts "never copied whole". Candidates are filtered on these outputs and only the winner's column is read. Added before any code exists, so the contract stays version 1. Rejected: a vDSP pass over the frozen frame's `z` at pick time.

### ADR-039 SC1 failure path: train layers 9, 10 and 11; 196 input allowed directly
- 2026-11-28, accepted (owner, round-2 review). If the 12/2 stub device check fails SC1, the 196-input stub is checked on the device the same day; R1 then trains layers 9, 10 and 11 (keeping the layer-11 interpretability spare; a third SAE adds 11-30 minutes) at the input that passed, and the ladder may go straight to 196. The block split follows `livescope.layer`, and the grid size follows `livescope.input_size`, so neither changes the contract version. Reason: one block is ~0.3 ms on the M4 Pro, so layer 9 alone cannot rescue a p50 above 25 ms, while dropping layer 11 would remove the RISK-5 fallback.

### ADR-040 Owner photos as committed named-top-1 fixtures in week 1
- 2026-11-28, accepted (owner, round-2 review). 3-4 of the owner's 12/2 photos are committed in `ml/tests/fixtures/owner-photos/` (resized to 1024 px, EXIF stripped) with `expected.tsv` holding the owner's hand-checked ImageNet class. Until they arrive, the named-top-1 tests in ml and app skip with the visible reason "no labelled owner fixtures yet (ADR-040)". Reason: generated fixtures have no hand-checkable class, and waiting for the w3 sample set leaves the class-order check (RISK-20) untested for two weeks.

### ADR-041 Committed ImageNet synset mapping
- 2026-11-28, accepted (owner, round-2 review). `ml/src/livescope_ml/data/imagenet_synsets.tsv` (1000 lines, wnid and first lemma, sorted-WNID order) is generated once from https://storage.googleapis.com/download.tensorflow.org/data/imagenet_class_index.json (public, no account; source SHA-256 `a1e7a966a1f601d39e4b43e119b3e7dd4a2ad3ea08cf69847cbaf021013767bc`, verified 2026-11-28 to hold 1000 sorted wnids from `n01440764` tench to `n15075141` toilet_tissue) and committed; the TSV's own hash is recorded in the w1-ml report and checked by a test, and names are cross-checked against torchvision's bundled category list. ~~ILSVRC2012 devkit `LOC_synset_mapping.txt`~~ replaced 2026-11-28: that file needs an account (Kaggle localisation package), and image-net.org was unreachable.

### ADR-042 Stub handoff through the main checkout's `artifacts/`; ml stubs first; host-less app tests
- 2026-11-28, accepted (owner, round-2 review). Both worktrees use the main checkout's gitignored `artifacts/`, resolved as `$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/artifacts`; `fetch-artifacts.sh --stub` reads from it by default. livescope-ml exports the stub set on 11/30 before any training code, so livescope-app never needs torch. App test targets are host-less logic tests in the `LiveScopeKit` package: they load models from `app/Artifacts/` through a build-time path, skip with a clear message when absent, never launch an app, open a window or touch the camera. The `.mlmodelc` presence check is a post-build script. Rejected: a throwaway stub exported by the app worker (needs torch, not the same graphs and sizes), app-hosted tests (would launch the Mac app and a camera prompt on the owner's screen).

### ADR-043 Visual direction A "Instrument"
- 2026-11-29, accepted (owner). The camera image is full-bleed on top and the 5-chip rail sits on a page panel below it; the rail panel and sheets follow the system light/dark setting; chrome over the camera uses black 48% capsules with white text in both appearances. Tokens are in `app/Packages/LiveScopeKit/Sources/LiveScopeUI/DesignTokens.swift` (type scale, spacing, Okabe-Ito Map palette, OKLab Spotlight colour map, ~~one indigo accent for the primary action~~ one warm amber accent since ADR-050). All w2 and w3 screens use these tokens (ADR-030). Rejected: B "Viewfinder" (everything floats over the camera; chip text sits on the moving image and light mode barely shows), kept only in the `work/app` history.

### ADR-044 One budget-capped rental, started before the 12/2 device check
- 2026-11-29, accepted (owner). vast.ai credit is $8.29 with auto top-up off; total project spend is capped at $7.00 (credit never below $1.29). R1 starts as soon as week 1 is merged instead of waiting for the 12/2 SC1 check, because the Mac proxy (encoder + top-k 5-6 ms) is far below the 25 ms gate; `stub-196` and the RISK-1 ladder remain the fallback. One rental runs R1 (layers 10 and 11 trained together) and, if the projected spend allows, the R2 labelling for both layers in the same session; otherwise it labels the layer the M1 metrics favour, recorded as a tentative M1 decision for the owner to confirm on 12/5. Offers are ranked by expected total cost (hourly price x expected hours + download $/GB x expected GB), with >= 16 vCPUs, >= 500 Mbps down, >= 150 GB disk, CUDA >= 12.8, reliability >= 0.98, and not in mainland China (Google Storage and Hugging Face downloads). ~~R1 after the 12/2 SC1 result; R2 as a second rental on 12/8~~ replaced 2026-11-29.

### ADR-045 Conductor-run spend watchdog
- 2026-11-29, accepted (owner). A local watchdog (`/tmp/livescope-watchdog/watchdog.py`, run by the conductor) polls credit and instances every 3 minutes and destroys every instance when credit projected 6 minutes ahead would fall below $1.59 (cap plus $0.30 for billing lag), when an instance runs longer than 7 hours, when the GPU stays below 10% utilisation for 45 minutes after a 40-minute setup grace, or when an instance is stopped (storage still bills). It logs only parsed fields, never the API key. The worker also destroys the instance itself as soon as results are copied back, and the conductor verifies that `vastai show instances` is empty afterwards and records the final credit.

### ADR-046 Contract 2: top-k slots 26/15/7
- 2026-11-29, tentative (conductor, RISK-18 trigger). R1 measured active features per patch (COCO held-out, p50 / p95) of 19 / 27 (G0), 8 / 15 (G1) and 3 / 7 (G2) at layer 10, similar at layer 11, so 8/8/16 left 35-37% of G0's and 13-15% of G1's activation mass outside the slots (rule: > 5%). Slots become the p95 counts capped at 48 in total: 26 / 15 / 7 (G2 one below its p95 of 8, where overflow mass was 0%). The encoder, tail and catalog formats do not change; only `LiveScopeTopK`, `livescope.slots` and the catalog's `slots` field do. CPU top-k cost grows with k; to be re-measured on the Mac and the device.

### ADR-047 SC9 picks the feature by its effect on the predicted class
- 2026-11-29, accepted (owner, delegated default). SC9's ablated feature f is the active non-dense feature with the largest activation x gradient attribution to the predicted class's probability; the control stays matched on mass and active-patch count with the random-direction fallback; the 80% gate and the 0.05 median margin are kept. SC9b on the owner-curated demo features (and related-versus-unrelated labelled features) complements it. Re-run on the Mac with the copied-back artefacts; no new rental unless strictly needed and within the cap. Caveat recorded for the writeup: choosing f by attribution makes SC9 a test of whether a class-relevant feature matters more than a comparable one, not of a randomly chosen feature. ~~f = top-mass feature (R1)~~ replaced 2026-11-29: share 0.52 at both layers, since the top-mass feature is a broad G0 feature in about 90% of images.

### ADR-048 Layer 11 for M1
- 2026-11-29, accepted (owner, delegated default). Layer 11 (`4addb00fe6ff`) is the read point: EV_8192 0.835 vs 0.820, SC13 0.816 vs 0.766, larger causal drop, 1,244 vs 971 shown labels. The causal tail has one block (block 12) before the head instead of two (ADR-003 trade-off). The 12/5 SC5 review can still overturn it; layer 10 (`0740cd2788a8`) stays exported as the alternative.

### ADR-049 Accept the residual slot overflow at 26/15/7
- 2026-11-29, tentative (conductor). On the 500 Open Images causal images, the activation mass outside the 26/15/7 slots is 0.6% / 10.1% / 6.7% (G0 / G1 / G2) at layer 11 and 0.7% / 5.5% / 4.2% at layer 10. The 5% rule is defined on the COCO held-out set, which was destroyed with the rental, and in R1 Open Images showed more overflow than COCO (G1 18% vs 13%). Overflow affects only ranking (rail, inspector, Map); Spotlight, ablation and the control read full `z` columns. So the slots stay at 26/15/7 (48, the cap) and no contract 3 is issued now. Revisit if a later rental re-measures on COCO above 5%, or if the inspector visibly misses features in the owner's device checks. Rejected for now: raising the 48-slot cap (contract churn during week 2 for a ranking-only effect).

### ADR-050 Visual v2: precision optical instrument
- 2026-11-29, accepted (owner request, references from Dribbble: Igor Lemeshkin "Manual AI Camera", Kai Williams "Clips XY pad", camera-HUD shots). Direction A is kept and pushed toward a precision instrument: always-dark capture screens with full-bleed image and dark glass chrome; Map as a dot-matrix field instead of solid patch fills; Spotlight as glow + hairline contour + pinned callout; corner brackets; rail as compact readout strips; level control as a tick scale with an amber index and a detent haptic (iOS); film-strip samples and a circular shutter toggle; SF Mono for every number; one warm amber accent, purple/indigo removed; HUD off in Release and a tiny corner line in Debug; the same language in S2-S5. Implemented in w2/w3-app (05365c6 .. 8d4534c); contrast >= 4.5:1 everywhere (worst 5.42:1). The references lend quality and kinds of elements, not content or layout. ADR-043's indigo accent is replaced by amber.
