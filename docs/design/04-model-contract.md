# 04 Model contract and catalog bundle

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). This file is the interface between `ml/` and `app/`. Contract version: **1**. Any change bumps the version and goes through the conductor ([02-architecture.md](02-architecture.md) section 5).

## 1. Common rules

- Three models, all Core ML `mlprogram`, saved as `.mlpackage` (Xcode compiles them to `.mlmodelc` at build time), minimum deployment target iOS 17 / macOS 14, fp16 compute precision (`compute_precision=ct.precision.FLOAT16`). The iOS 18 target was measured in spike A and gives only ~10% on the tail (1.68 -> 1.52 ms at batch 3 on M4 Pro), so iOS 17 stays (ADR-011).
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
| `livescope.slots` | `8,8,16` | top-k slots per group |
| `livescope.git` | short commit of `ml/` used to export | |

The app refuses to run (S1 `modelError`, with the reason text) if any model's contract differs from the one the app was built for, if the three `sae_id` values differ, or if the catalog's `saeId` differs from the encoder's.

## 2. `LiveScopeEncoder` and `LiveScopeTopK`

### 2.1 `LiveScopeEncoder`

Inputs:

| Name | Type | Shape | Notes |
|-|-|-|-|
| `image` | Image, RGB, 8 bit | 224 x 224 | `scale = 1/255`, no bias; ImageNet mean/std normalisation is the first op inside the graph (coremltools 9.0 rejects a per-channel ImageType scale, spike A). The app passes a 224x224 `kCVPixelFormatType_32BGRA` pixel buffer. |

Graph: normalise -> patch embed -> prepend CLS + 4 registers, add the fixed 16x16 position embedding -> `blocks[0..9]` -> split tokens -> SAE encoder on the 256 patch tokens: `x_n = c * (x - mu)`, `a = ReLU((x_n - b_dec) @ W_enc + b_enc)`, `z = a * (a > theta)`.

Outputs:

| Name | Dtype | Shape | Content |
|-|-|-|-|
| `z` | float16 | [1, 256, 8192] | thresholded SAE activations per patch (4 MB); consumed by `LiveScopeTopK` only, never copied into Swift arrays |
| `featureMax` | float16 | [1, 8192] | max of `z` over the 256 patches, per feature (used for "Find in camera" and S5 `inactive` checks on features outside the slots) |
| `residual` | float16 | [1, 261, 384] | all tokens at the read point in raw (un-normalised) space, order: CLS, 4 registers, 256 patches row-major from top-left |

### 2.2 `LiveScopeTopK`

Input `z` float16 [1, 256, 8192] (the encoder's output, passed as the same `MLMultiArray`; zero-copy via `MLPredictionOptions.outputBackings` [verify in w1-app]).

Graph: three slices (0-511, 512-2047, 2048-8191), `topk` per slice with k = 8, 8, 16, values concatenated (float concat is fine).

Outputs:

| Name | Dtype | Shape | Content |
|-|-|-|-|
| `indices_g0` | int32 | [1, 256, 8] | group-local ids in G0; global id = local + 0 |
| `indices_g1` | int32 | [1, 256, 8] | group-local ids in G1; global id = local + 512 |
| `indices_g2` | int32 | [1, 256, 16] | group-local ids in G2; global id = local + 2048 |
| `values` | float16 | [1, 256, 32] | `z` for those ids; slots 0-7 = G0, 8-15 = G1, 16-31 = G2, each range sorted descending; 0 means the slot is empty and its index must be ignored |

The app builds `FeatureFrame` by adding the group offsets and interleaving the three index tensors into the 32-slot layout (256 x 32 integer adds per frame). With a random SAE about 18 of 32 slots per patch were non-zero in spike A.

Patch index `p` = `row * 16 + col`, row 0 at the top of the upright image, col 0 at the left. The same convention is used in `stats`, hit testing and the catalog.

Fallback if the encoder-to-top-k handoff is slow on the A18 Pro (trigger in [10-risks.md](10-risks.md) R2): replace `LiveScopeTopK` with a Swift top-k over `z` using Accelerate, keeping the same `FeatureFrame` output; the contract version stays 1 because the encoder and catalog do not change.

## 3. `LiveScopeTail`

Inputs:

| Name | Dtype | Shape | Notes |
|-|-|-|-|
| `residual` | float16 | [3, 261, 384] | fixed batch of 3: row 0 original, row 1 feature ablated, row 2 matched control ablated; same token order as the encoder's `residual` |

Graph: `blocks[10..11]` -> final norm -> concat(CLS, mean of the 256 patch tokens) -> linear head 768 -> 1000.

Outputs:

| Name | Dtype | Shape | Content |
|-|-|-|-|
| `logits` | float16 | [3, 1000] | ImageNet-1k class logits per row; the app applies softmax |

Class names ship in the catalog (`classes.json`, the standard 1000 ImageNet class names in index order).

## 4. Feature catalog bundle

Folder `FeatureCatalog/` copied into the app bundle as a folder reference by `app/scripts/fetch-artifacts.sh`.

| File | Format | Size estimate |
|-|-|-|
| `catalog.json` | UTF-8 JSON, schema below | ~1.5 MB |
| `thumbs.bin` | concatenated JPEG thumbnails (96x96, quality 75); offsets in `catalog.json` | <= 40 MB |
| `decoder.f16` | little-endian float16, row-major [8192, 384]: row f = raw-space residual contribution of feature f per unit activation, i.e. `W_dec[f] / c` | 6.3 MB |
| `classes.json` | array of 1000 strings | 30 KB |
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
  "metrics": {"ev": [0.61, 0.70, 0.78], "l0": 31.8, "dead": 0.04},
  "features": [
    {
      "id": 17,
      "group": 0,
      "label": "dog fur",
      "labelSource": "vlm",
      "labelShown": true,
      "confidence": 0.88,
      "consistency": 5,
      "frequency": 0.012,
      "scale": 3.41,
      "dense": false,
      "thumbs": [[102400, 3120, 5531], [105520, 2987, 812]]
    }
  ]
}
```

- `features` has exactly `dSae` entries in id order. `label` may be empty when `labelSource` is `none`. `labelSource` in {`vlm`, `manual`, `none`}. `thumbs` is a list of [byte offset, byte length, attribution index] into `thumbs.bin` and `attributions.json`.
- Thumbnail budget: 6 thumbnails for features with `labelShown`, 2 for other non-dead features, 0 for dead. At ~3 KB per thumbnail and an expected ~3,500 shown labels: 3,500 x 6 + 4,000 x 2 = 29k thumbnails, ~87 MB, which is over budget, so the bundle writer lowers quality to 65 and falls back to 4 thumbnails for shown labels until `thumbs.bin <= 40 MB` [verify actual sizes in w2-ml].
- Total catalog budget: <= 50 MB. Total app download budget: <= 150 MB (SC11). Measured in spike A: encoder 41 MB (blocks 0-9 plus the 3.1M-parameter SAE encoder, fp16), top-k model < 1 MB, tail 8.3 MB; about 50 MB of models.

## 5. Stub artefacts for development

`livescope export --stub` writes a full contract-version-1 set (all three models) from a randomly initialised SAE with a deterministic seed and an 8-feature fake catalog padded to 8,192 entries (`labelSource = none` for the rest) and 16 grey-gradient thumbnails. `app/Fixtures/` holds a copy of the stub catalog (small) so unit and snapshot tests never depend on the real release set; the stub models themselves are fetched from a local path by `fetch-artifacts.sh --stub`, since `.mlpackage` files never enter git.

## 6. Contract tests

- ml: `test_contract.py` loads the three exported packages, asserts the per-model compute-plan rules (encoder: no int `concat`, >= 95% of ops ANE-preferred via `MLComputePlan`), with coremltools, names, shapes, dtypes, metadata keys and slot ordering on 4 images; `bundle --check` validates `catalog.json` against a JSON Schema kept in `ml/src/livescope_ml/schema/catalog.v1.json`.
- app: `ModelContractTests` load the three stub models, check the same names, shapes, dtypes and metadata, check the group-offset interleaving into `FeatureFrame`, and decode a fixture `catalog.json`; a mismatch test checks that the `modelError` reason text names both ids.
