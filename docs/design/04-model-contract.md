# 04 Model contract and catalog bundle

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). This file is the interface between `ml/` and `app/`. Contract version: **1** (not yet implemented). Any change bumps the version and goes through the conductor ([02-architecture.md](02-architecture.md) section 5). The one change already expected: the per-group slot counts 8/8/16 are provisional until R1 measures per-group active counts (section 2.2); if they change, the conductor publishes contract 2 before w2-app switches to the real catalog (ADR-014).

## 1. Common rules

- Three models, all Core ML `mlprogram`, minimum deployment target iOS 17 / macOS 14, fp16 compute precision (`compute_precision=ct.precision.FLOAT16`). The iOS 18 target was measured in spike A and gives only ~10% on the tail (1.68 -> 1.52 ms at batch 3 on M4 Pro), so iOS 17 stays (ADR-011).
- Packaging: `ml` exports `.mlpackage`; `app/scripts/fetch-artifacts.sh` copies them into `app/Artifacts/` (gitignored), and `project.yml` lists them in the app targets' Sources build phase so Xcode compiles each to `.mlmodelc` at build time [verify xcodegen's default build phase for `.mlpackage`; if it treats them as plain resources, the script runs `xcrun coremlcompiler compile` and copies `.mlmodelc` instead]. The app target resolves the three compiled model URLs from its bundle and passes them into `FeatureEngine` and `CausalEngine`; `LiveScopeKit` never looks up bundle resources itself.
- Why three and not one fused model (ADR-018): in spike A the fused head (backbone + SAE + in-graph top-k) took 16.5 ms p50 on the M4 Pro Neural Engine, of which top-k and its int32 outputs were ~13 ms, while backbone + SAE alone took ~3 ms. Splitting the top-k into a small CPU model brought the pair to 5.5 ms p50 ([spike-coreml-export.md](../research/spike-coreml-export.md)).
- Compute units, fixed per model (ADR-019):

| Model | Compute units | Why |
|-|-|-|
| `LiveScopeEncoder` | `.cpuAndNeuralEngine` | 274+ of its ops are ANE-eligible; no top-k inside |
| `LiveScopeTopK` | `.cpuOnly` | 1.15 ms on CPU; top-k and int32 casts are slow on the ANE, and a fused top-k returned wrong results on the GPU in spike A |
| `LiveScopeTail` | `.cpuAndNeuralEngine` | 56/56 ops on the ANE, 1.7 ms at batch 3 |

  Never use `.cpuAndGPU` or `.all` for a model that contains top-k.
- Graph rules learned in spike A: never concatenate integer tensors inside a graph (one int `concat` pushed the whole 282-op model off the ANE); never carry feature ids in fp16 (exact only up to 2048).
- Every model carries `userDefinedMetadata`:

| Key | Example | Meaning |
|-|-|-|
| `livescope.contract` | `1` | contract version |
| `livescope.role` | `encoder`, `topk` or `tail` | |
| `livescope.sae_id` | `9c1b2e7f40aa` | SAE checkpoint id (section 10 of [03-ml-pipeline.md](03-ml-pipeline.md)) |
| `livescope.backbone` | `dinov2_vits14_reg` | |
| `livescope.layer` | `10` | read point (output of the 10th block) |
| `livescope.input_size` | `224` | |
| `livescope.groups` | `512,2048,8192` | Matryoshka prefix sizes |
| `livescope.slots` | `8,8,16` | top-k slots per group; the app reads the slot layout from this key rather than hard-coding it |
| `livescope.git` | short commit of `ml/` used to export | |

The app refuses to run (S1 `modelError`, with the reason text) if any model's contract differs from the one the app was built for, if the three `sae_id` values differ, or if the catalog's `saeId` differs from the encoder's.

## 2. `LiveScopeEncoder` and `LiveScopeTopK`

### 2.1 `LiveScopeEncoder`

Inputs:

| Name | Type | Shape | Notes |
|-|-|-|-|
| `image` | Image, RGB, 8 bit | 224 x 224 | `scale = 1/255`, no bias; ImageNet mean/std normalisation is the first op inside the graph (coremltools 9.0 rejects a per-channel ImageType scale, spike A). The app passes a 224x224 `kCVPixelFormatType_32BGRA` pixel buffer. |

Graph, in DINOv2's own token-assembly order (`prepare_tokens_with_masks`, which spike A reproduced with max abs diff 0.0):
1. normalise -> patch embed (256 tokens);
2. prepend CLS -> add the fixed position embedding to CLS and the 256 patches only (precomputed for the 16x16 grid);
3. insert the 4 register tokens after CLS (registers get no position embedding) -> 261 tokens ordered CLS, the 4 registers, the 256 patches;
4. `blocks[0..9]`;
5. split tokens; SAE encoder on the 256 patch tokens: `x_n = c * (x - mu)`, `a = ReLU((x_n - b_dec) @ W_enc + b_enc)`, `z = a * (a > theta)`.

Outputs:

| Name | Dtype | Shape | Content |
|-|-|-|-|
| `z` | float16 | [1, 256, 8192] | thresholded SAE activations per patch (4 MB); handed whole only to `LiveScopeTopK`. The app never copies it whole, but reads single feature columns from it (256 values at stride 8192) for exact Spotlight and ablation (section 2.3). |
| `featureMax` | float16 | [1, 8192] | max of `z` over the 256 patches, per feature (presence check for "Find in camera" and S5 `inactive`) |
| `residual` | float16 | [1, 261, 384] | all tokens at the read point in raw (un-normalised) space, order: CLS, 4 registers, 256 patches row-major from top-left |

### 2.2 `LiveScopeTopK`

Input `z` float16 [1, 256, 8192] (the encoder's output, passed as the same `MLMultiArray`; zero-copy via `MLPredictionOptions.outputBackings` [verify in w1-app]).

Graph: three slices (0-511, 512-2047, 2048-8191), `topk` per slice with k = 8, 8, 16 (provisional), values concatenated (float concat is fine).

Outputs:

| Name | Dtype | Shape | Content |
|-|-|-|-|
| `indices_g0` | int32 | [1, 256, 8] | group-local ids in G0; global id = local + 0 |
| `indices_g1` | int32 | [1, 256, 8] | group-local ids in G1; global id = local + 512 |
| `indices_g2` | int32 | [1, 256, 16] | group-local ids in G2; global id = local + 2048 |
| `values` | float16 | [1, 256, 32] | `z` for those ids; slots 0-7 = G0, 8-15 = G1, 16-31 = G2, each range sorted descending; 0 means the slot is empty and its index must be ignored |

The app builds `FeatureFrame` by adding the group offsets and interleaving the three index tensors into the 32-slot layout (256 x 32 integer adds per frame). With a random SAE about 18 of 32 slots per patch were non-zero in spike A; that says nothing about a trained Matryoshka SAE, where G0 (which must reconstruct alone) is the group most likely to exceed its slots.

Slot sizing rule: `livescope eval` reports, per group, the active count per patch (p50, p95, max) and the share of patches and of activation mass that fall outside the slots (03 section 6). If any group's overflow share of activation mass exceeds 5% on the held-out set, slots are resized to that group's p95 active count (total kept at <= 48) and the contract goes to version 2 before w2-app uses the real catalog (RISK-18 in [10-risks.md](10-risks.md)).

Slots feed what is ranked (rail scores, inspector rows, Map). Anything that must be exact for one feature (Spotlight heatmap, ablation, causal control) reads that feature's `z` column instead (section 2.3), so slot overflow can bias rankings but never the heatmap or the edit.

Patch index `p` = `row * 16 + col`, row 0 at the top of the upright image, col 0 at the left. The same convention is used in `stats`, hit testing and the catalog.

Fallback if the encoder-to-top-k handoff is slow on the A18 Pro (trigger in [10-risks.md](10-risks.md) RISK-2): replace `LiveScopeTopK` with a Swift top-k over `z` using Accelerate, keeping the same `FeatureFrame` output; the contract version stays because the encoder and catalog do not change.

### 2.3 Feature columns

`FeatureEngine` keeps each frame's `z` `MLMultiArray` alive until the frame's output is replaced (and, while frozen, for the frozen frame). Before releasing it, it extracts `FeatureColumn`s (256 fp16 values, one per patch) for: the Spotlight feature, the 5 rail features, and, in S5, the ablated feature and its matched control. That is at most 8 x 256 strided reads per frame. A frozen frame keeps its `z` (4 MB), so the inspector and S5 can read any feature's exact column on demand.

## 3. `LiveScopeTail`

Inputs:

| Name | Dtype | Shape | Notes |
|-|-|-|-|
| `residual` | float16 | [3, 261, 384] | fixed batch of 3: row 0 original, row 1 feature ablated, row 2 control ablated (matched feature, or the random-direction fallback; see [06-causal-demo.md](06-causal-demo.md)); same token order as the encoder's `residual` |

Graph: `blocks[10..11]` -> final norm -> concat(CLS, mean of the 256 patch tokens; registers excluded) -> linear head 768 -> 1000.

Outputs:

| Name | Dtype | Shape | Content |
|-|-|-|-|
| `logits` | float16 | [3, 1000] | ImageNet-1k class logits per row; the app applies softmax |

Class names (`classes.json`): index i names logit i. Pinned source: the ILSVRC2012 1000 synsets in sorted WNID order (index 0 `n01440764` tench, index 999 `n15075141` toilet tissue), the order DINOv2's linear head was trained with (torchvision `ImageFolder` sorts class folders); the display name is the first lemma of each synset from the ILSVRC2012 devkit `LOC_synset_mapping.txt`. `bundle.py` generates the file from that mapping; it is never copied from an ad-hoc list. Tests check the named top-1 on fixture photos (section 6).

## 4. Feature catalog bundle

Folder `FeatureCatalog/` copied into the app bundle as a folder reference by `app/scripts/fetch-artifacts.sh`.

| File | Format | Size estimate |
|-|-|-|
| `catalog.json` | UTF-8 JSON, schema below | 2-2.5 MB (8,192 entries at ~250-300 bytes) |
| `thumbs.bin` | concatenated JPEG thumbnails (80x80, quality 60); offsets in `catalog.json` | ~35 MB |
| `decoder.f16` | little-endian float16, row-major [8192, 384]: row f = raw-space residual contribution of feature f per unit activation, i.e. `W_dec[f] / c` | 6.3 MB |
| `classes.json` | array of 1000 strings (section 3) | 30 KB |
| `attributions.json` | array of {imageId, author, authorUrl, originalUrl, license} for every image that appears in `thumbs.bin` | ~2 MB |

`catalog.json` schema (JSON, keys in camelCase):

```json
{
  "contract": 1,
  "saeId": "9c1b2e7f40aa",
  "dSae": 8192,
  "groups": [512, 2048, 8192],
  "slots": [8, 8, 16],
  "layer": 10,
  "interim": false,
  "metrics": {"ev": [0.61, 0.70, 0.78], "l0": 31.8, "dead": 0.04},
  "features": [
    {
      "id": 17,
      "group": 0,
      "label": "dog fur",
      "labelSource": "vlm",
      "labelShown": true,
      "confidence": 0.9375,
      "consistency": 5,
      "frequency": 0.012,
      "scale": 3.41,
      "dense": false,
      "thumbs": [[102400, 1620, 5531], [104020, 1587, 812]]
    }
  ]
}
```

- `features` has exactly `dSae` entries in id order. `label` may be empty when `labelSource` is `none`. `labelSource` in {`vlm`, `manual`, `none`}. `thumbs` is a list of [byte offset, byte length, attribution index] into `thumbs.bin` and `attributions.json`. `scale` is the feature's 99th-percentile activation and is the only normaliser the app uses (rail score, inspector bar, Spotlight); no `max` is exported.
- `interim: true` marks the w1 interim catalog (real thumbnails, no labels, all `labelSource = none`) that w2-app develops against from 12/6.
- Thumbnail tiers (ADR-032): 4 thumbnails for features with `labelShown`, 2 for other non-dead features, 0 for dead. Estimate at ~1.6 KB per 80x80 q60 JPEG [verify on the R1 subset] and ~3,500 shown labels: 3,500 x 4 + 4,000 x 2 = 22k thumbnails, ~35 MB.
- Budget ceiling: `thumbs.bin <= 50 MB - (decoder.f16 + catalog.json + attributions.json + classes.json)`, about 39-40 MB. If the measured size exceeds it, `bundle` steps down a fixed ladder until it fits: shown 4 -> 3, then other 2 -> 1, then quality 60 -> 50. `bundle` prints measured bytes per tier so the step is chosen from data, and `bundle --check` fails only if the last step still does not fit.
- UI counts follow the tiers: S2 rows show up to 2 inline crops, S4 and S5 `inactive` show up to 4 (2 for unlabelled features). `CatalogTests` assert the per-tier counts so the UI and the bundle writer cannot drift.
- Total catalog budget: <= 50 MB. Total app download budget: <= 150 MB (SC11). Measured in spike A: encoder 41 MB (blocks 0-9 plus the 3.1M-parameter SAE encoder, fp16), top-k model < 1 MB, tail 8.3 MB; about 50 MB of models.

## 5. Stub artefacts for development

`livescope export --stub` writes a full contract-version-1 set (all three models) from a randomly initialised SAE with a deterministic seed and an 8-feature fake catalog padded to 8,192 entries (`labelSource = none` for the rest) and 16 generated gradient thumbnails. `app/Fixtures/` holds a copy of the stub catalog (small) so unit and snapshot tests never depend on the real release set; the stub models themselves are fetched from a local path by `fetch-artifacts.sh --stub`, since `.mlpackage` files never enter git. From 12/6 the interim catalog (section 4) replaces the stub for development; fixtures stay stub-based.

## 6. Contract tests

- ml: `test_contract.py` loads the three exported packages with coremltools and checks names, shapes, dtypes, metadata keys and slot ordering on 4 images; asserts the compute-plan rules (no int `concat`, >= 95% of encoder ops ANE-preferred via `MLComputePlan`); asserts the stem equals `prepare_tokens_with_masks` elementwise (CLS, then registers, then patches; registers without position embedding). `bundle --check` validates `catalog.json` against `ml/src/livescope_ml/schema/catalog.v1.json`, the per-tier thumbnail counts and the size ceiling, and runs the tail on 4 fixture photos asserting the named top-1 (`classes.json[argmax]`) equals a hand-checked expectation.
- app: `ModelContractTests` load the three stub models, check the same names, shapes, dtypes and metadata, check the group-offset interleaving into `FeatureFrame` and single-column reads from `z`, and decode a fixture `catalog.json`; a mismatch test checks that the `modelError` reason text names both ids; `CatalogTests` check per-tier thumbnail counts and that the named top-1 of the w3 sample-photo fixtures matches.
