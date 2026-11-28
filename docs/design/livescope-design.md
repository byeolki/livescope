# LiveScope design

Version 1.0-draft, 2026-11-28. Single source of truth for LiveScope. The spec is split into numbered parts; this index carries the summary, the gates and the change log. Normative content changes only with the owner's approval and a new log entry.

Point an iPhone at anything and see, live and on-device, which interpretable features a vision transformer uses, patch by patch, from coarse to fine, and what happens to the model's own answer when one is removed.

## Parts

| Part | Content |
|-|-|
| [01-product.md](01-product.md) | goals, non-goals, success criteria, user flows, every screen and state |
| [02-architecture.md](02-architecture.md) | system diagram, `ml/` modules, `app/` targets and packages, ownership |
| [03-ml-pipeline.md](03-ml-pipeline.md) | datasets and licences, streaming, SAE, training, metrics, feature stats, labelling, artefacts |
| [04-model-contract.md](04-model-contract.md) | Core ML encoder, top-k and tail contract, catalog bundle format and size budget |
| [05-app-runtime.md](05-app-runtime.md) | camera, preprocessing, concurrency, rendering, EMA + hysteresis, hit testing, budgets, macOS target |
| [06-causal-demo.md](06-causal-demo.md) | ablation mechanism, readout, credibility, rejected alternatives |
| [07-verification.md](07-verification.md) | test layers, gate-to-test matrix, on-device script |
| [08-demo-and-writeup.md](08-demo-and-writeup.md) | video shot list, writeup outline, README plan |
| [09-schedule.md](09-schedule.md) | milestones, day plan, GPU rentals, cut order, open questions for the owner |
| [10-risks.md](10-risks.md) | risks, mitigations, measured fallback triggers |
| [11-decisions.md](11-decisions.md) | decision log (ADR-001...) |
| [12-licensing.md](12-licensing.md) | licences and attribution |

Research behind the decisions: [spike-coreml-export.md](../research/spike-coreml-export.md), [spike-sae-throughput.md](../research/spike-sae-throughput.md), [spike-labeling.md](../research/spike-labeling.md). Plans: `docs/plans/livescope-w{1,2,3}-{ml,app}.md`, `livescope-w4-ship.md`.

## Summary of the design

- Backbone DINOv2 ViT-S/14 with registers at 224x224; SAE reads the patch tokens after block 10 of 12.
- Matryoshka BatchTopK SAE 384 -> 8,192 (levels 512 / 2,048 / 8,192), k = 32, trained by us on 200M patch tokens streamed from COCO 2017 on one rented RTX 5090.
- Three Core ML models: an encoder on the Neural Engine (backbone to block 10 fused with the SAE encoder) returns SAE activations and the residual; a small CPU model picks the per-level top-k features per patch; a tail (blocks 11-12 + DINOv2's ImageNet linear head) gives the causal readout. Measured on the M4 Pro: 5.5 ms per frame for encoder + top-k, 1.7 ms for the tail at batch 3; parity cosine 0.9999.
- Labels by Qwen3-VL-8B on top-activating Open Images crops, confidence from held-out detection scoring, hand check by the owner.
- SwiftUI app on a shared Swift package for iOS and a macOS webcam target; Metal overlay of the analysed frame; time-based EMA + hysteresis for a stable feature rail.
- Originality: live Matryoshka zoom and a live causal ablation with a matched random control.

## Gates (pass/fail, end of week 1 unless noted)

| Gate | Threshold |
|-|-|
| Model latency (encoder + top-k) on iPhone 16 Pro | p50 <= 25 ms; camera loop >= 20 fps (fallback below 15 fps) |
| Core ML fp16 vs PyTorch | patch cosine >= 0.99, top-10 feature overlap >= 80% |
| SAE | explained variance >= 75%, dead < 10%, training <= 8 h |
| Interpretability (week 2) | 50 random features hand-checked: >= 60% meaningful; VLM label accuracy >= 60% |
| Stability (week 2-3) | static scene consecutive-frame top-5 Jaccard >= 0.6 |

Full list with IDs SC1-SC11 in [01-product.md](01-product.md) section 4, test mapping in [07-verification.md](07-verification.md).

## Change log

| Version | Date | Change |
|-|-|-|
| 0.1 | 2026-11-28 | first tentative decisions and gates |
| 1.0-draft | 2026-11-28 | full spec split into parts 01-12; datasets changed to COCO (training) and Open Images (crops) (ADR-004); MobileCLIP scoring replaced with VLM held-out detection (ADR-008); causal readout fixed to DINOv2's linear head (ADR-007, ADR-010); per-level top-k slots (ADR-014); head split into ANE encoder + CPU top-k after spike A (ADR-018, ADR-019); layer-11 spare SAE in R1 after spike B (ADR-020); spike results added |
