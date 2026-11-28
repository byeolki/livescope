# 04 Model contract and catalog bundle

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). This file is the interface between `ml/` and `app/`. Contract version: **1**. Any change bumps the version and goes through the conductor ([02-architecture.md](02-architecture.md) section 5).

## 1. Common rules

- Format: Core ML `mlprogram`, saved as `.mlpackage`, minimum deployment target iOS 17 / macOS 14, fp16 compute precision (`compute_precision=ct.precision.FLOAT16`) [spike A: iOS 18 target only if it is measurably faster; then the minimum OS rises, ADR-011].
- Compute units used by the app: `.cpuAndNeuralEngine` by default; `.all` as the first latency fallback.
- Every model carries `userDefinedMetadata`:

| Key | Example | Meaning |
|-|-|-|
| `livescope.contract` | `1` | contract version |
| `livescope.role` | `head` or `tail` | |
| `livescope.sae_id` | `9c1b2e7f40aa` | SAE checkpoint id (section 10 of [03-ml-pipeline.md](03-ml-pipeline.md)) |
| `livescope.backbone` | `dinov2_vits14_reg` | |
| `livescope.layer` | `10` | read point (output of the 10th block) |
| `livescope.input_size` | `224` | |
| `livescope.groups` | `512,2048,8192` | Matryoshka prefix sizes |
| `livescope.slots` | `8,8,16` | top-k slots per group |
| `livescope.git` | short commit of `ml/` used to export | |

The app refuses to run (S1 `modelError`, with the reason text) if the contract differs from the one it was built for, if head and tail `sae_id` differ, or if the catalog's `saeId` differs from the head's.

## 2. `LiveScopeHead`

Inputs:

| Name | Type | Shape | Notes |
|-|-|-|-|
| `image` | Image, RGB, 8 bit | 224 x 224 | `scale = 1/255`, no bias; ImageNet mean/std normalisation is the first op inside the graph (ImageType offers only a scalar scale, so per-channel std cannot be expressed in the input type). The app passes a 224x224 `kCVPixelFormatType_32BGRA` pixel buffer. |

Graph: normalise -> patch embed -> prepend CLS + 4 registers, add the fixed 16x16 position embedding -> `blocks[0..9]` -> split tokens -> SAE encoder on the 256 patch tokens: `x_n = c * (x - mu)`, `a = ReLU((x_n - b_dec) @ W_enc + b_enc)`, `z = a * (a > theta)` -> per-group top-k.

Outputs:

| Name | Dtype | Shape | Content |
|-|-|-|-|
| `indices` | int32 | [1, 256, 32] | global feature ids; slots 0-7 from G0 (ids 0-511), 8-15 from G1 (512-2047), 16-31 from G2 (2048-8191); within each group sorted by value, descending |
| `values` | float16 | [1, 256, 32] | `z` for those ids; 0 means the slot is empty (its index is then arbitrary and must be ignored) |
| `featureMax` | float16 | [1, 8192] | max of `z` over the 256 patches, per feature (used for "Find in camera" and S5 `inactive` checks on features outside the slots) |
| `residual` | float16 | [1, 261, 384] | all tokens at the read point in raw (un-normalised) space, order: CLS, 4 registers, 256 patches row-major from top-left |

Patch index `p` = `row * 16 + col`, row 0 at the top of the upright image, col 0 at the left. The same convention is used in `stats`, hit testing and the catalog.

Fallback if top-k cannot stay in the graph or costs too much on the Neural Engine (spike A records which applies): Core ML has no sparse output type, so the head would output `z` as `values_dense` [1, 256, 8192] fp16 (4 MB per frame) and the app would run the per-group top-k in Swift with Accelerate. That is contract version 2 and is only adopted if spike A or w1-ml shows in-graph top-k failing.

## 3. `LiveScopeTail`

Inputs:

| Name | Dtype | Shape | Notes |
|-|-|-|-|
| `residual` | float16 | [3, 261, 384] | fixed batch of 3: row 0 original, row 1 feature ablated, row 2 matched control ablated; same token order as the head's `residual` |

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
- Total catalog budget: <= 50 MB. Total app download budget: <= 150 MB (SC11). Head fp16 ~36 MB (backbone ~18M parameters through block 10 plus a 3.1M-parameter encoder), tail ~8 MB [replace with spike A sizes].

## 5. Stub artefacts for development

`livescope export --stub` writes a full contract-version-1 set from a randomly initialised SAE with a deterministic seed and an 8-feature fake catalog padded to 8,192 entries (`labelSource = none` for the rest) and 16 grey-gradient thumbnails. `app/Fixtures/` holds a copy of the stub catalog (small) so unit and snapshot tests never depend on the real release set; the stub models themselves are fetched from a local path by `fetch-artifacts.sh --stub`, since `.mlpackage` files never enter git.

## 6. Contract tests

- ml: `test_contract.py` loads the exported packages with coremltools, checks names, shapes, dtypes, metadata keys and slot ordering on 4 images; `bundle --check` validates `catalog.json` against a JSON Schema kept in `ml/src/livescope_ml/schema/catalog.v1.json`.
- app: `ModelContractTests` load the stub models, check the same names, shapes, dtypes and metadata, and decode a fixture `catalog.json`; a mismatch test checks that the `modelError` reason text names both ids.
