# LiveScope design

Version 1.2-draft, 2026-11-28. Single source of truth for LiveScope. The spec is split into numbered parts; this index carries the summary, the gates and the change log. Normative content changes only with the owner's approval and a new log entry.

Point an iPhone at anything and see, live and on-device, which interpretable features a vision transformer uses, patch by patch, from coarse to fine, and what happens to the model's own answer when one is removed.

Hackathon: Arbiter Hacks V1, General track, deadline 2026-12-21 14:00 KST; criteria Technical Execution 35, Innovation & Originality 25, Completeness & Polish 25, Presentation & Demo Clarity 15 (https://arbiter-hacks-v1.devpost.com/, ADR-021).

## Parts

| Part | Content |
|-|-|
| [01-product.md](01-product.md) | goals, non-goals, success criteria SC1-SC13, user flows, every screen and state |
| [02-architecture.md](02-architecture.md) | system diagram, `ml/` modules, `app/` targets and packages, ownership |
| [03-ml-pipeline.md](03-ml-pipeline.md) | datasets and licences, streaming, SAE, training, metrics, feature stats, labelling, causal and zoom checks, artefacts |
| [04-model-contract.md](04-model-contract.md) | Core ML encoder, top-k and tail contract, feature columns, catalog bundle format and size budget |
| [05-app-runtime.md](05-app-runtime.md) | camera, preprocessing, concurrency, rendering and snapshots, EMA + hysteresis with level-aware rail, hit testing, causal runtime, budgets, macOS target |
| [06-causal-demo.md](06-causal-demo.md) | ablation mechanism, control, credibility, choreography, rejected alternatives |
| [07-verification.md](07-verification.md) | test layers, gate-to-test matrix, on-device script |
| [08-demo-and-writeup.md](08-demo-and-writeup.md) | rules, video shot list and production plan, writeup outline, README and gallery |
| [09-schedule.md](09-schedule.md) | milestones, day plan, GPU rentals, cut tiers, open questions for the owner |
| [10-risks.md](10-risks.md) | risks, mitigations, measured fallback triggers |
| [11-decisions.md](11-decisions.md) | decision log (ADR-001 to ADR-050) |
| [12-licensing.md](12-licensing.md) | licences and attribution |

Research behind the decisions: [spike-coreml-export.md](../research/spike-coreml-export.md), [spike-sae-throughput.md](../research/spike-sae-throughput.md), [spike-labeling.md](../research/spike-labeling.md). Reviews: `docs/reviews/2026-11-28-design-fable-5-2.json`, `docs/reviews/2026-11-28-verify-opus-5.json`, `docs/reviews/2026-11-28-round2-fable-5-2.json`. Week-1 plans are `ready-for-implementation`; later plans stay drafts until their milestone. Plans: `docs/plans/livescope-w{1,2,3}-{ml,app}.md`, `livescope-w2-video.md`, `livescope-w4-ship.md`.

## Summary of the design

- Backbone DINOv2 ViT-S/14 with registers at 224x224; the SAE reads the patch tokens after block 10 of 12 (a layer-11 spare is trained too and the layer is chosen at M1 from measured numbers).
- Matryoshka BatchTopK SAE 384 -> 8,192 (levels 512 / 2,048 / 8,192), k = 32, trained by us on 200M patch tokens streamed from COCO 2017 on one rented RTX 5090.
- Three Core ML models: an encoder on the Neural Engine (backbone to block 10 fused with the SAE encoder) returns SAE activations and the residual; a small CPU model picks the per-level top-k features per patch for ranking; a tail (blocks 11-12 + DINOv2's ImageNet linear head) gives the causal readout. Exact per-feature work (Spotlight, ablation) reads single activation columns. Measured on the M4 Pro: 5.5 ms per frame for encoder + top-k, 1.7 ms for the tail at batch 3; parity cosine 0.9999.
- Labels by Qwen3-VL-8B on top-activating Open Images crops, confidence from held-out detection scoring with hard negatives, hand checks by the owner at M1 (unlabelled) and M2 (labelled).
- SwiftUI app on a shared Swift package for iOS and a macOS webcam target that shows the phone layout in a window; Metal overlay of the analysed frame; time-based EMA + hysteresis and a level-aware rail.
- Innovation: live Matryoshka zoom (SC12) and a causal ablation with a control matched on size and spread (SC9, SC9b), computed on the frozen frame for a stable, reproducible demo.
- Early validation: SC5, SC9 and SC12 for both layers by 12/5; an interim real catalog in the app from 12/6; the video skeleton from 12/9.

## Gates (pass/fail at the milestone named)

| Gate | Threshold | When |
|-|-|-|
| Model latency (encoder + top-k) on iPhone 16 Pro | p50 <= 25 ms; camera loop >= 20 fps (15-20 fps runs the fallback ladder) | 12/2 stub (gates R1), 12/5 real |
| Core ML fp16 vs PyTorch | patch cosine >= 0.99, top-10 feature overlap >= 80% | M1 |
| SAE | explained variance >= 75%, dead < 10%, training <= 8 h | M1 |
| Interpretability | 50 random features per layer hand-checked (unlabelled): >= 60% meaningful | M1 |
| Causal specificity | ablation beats the matched control in >= 80% of 500 images, median margin >= 0.05 | M1 |
| Zoom visibility | Map change Coarse vs Fine >= 30%, Fine-only coverage >= 10% | M1 |
| Labels | label accuracy >= 60% (uniform sample); shown labels >= 85% correct | M2 |
| Stability | static scene consecutive-frame top-5 Jaccard >= 0.6; rail changes <= 1 per 5 s | M3 |

Full list with IDs SC1-SC13 in [01-product.md](01-product.md) section 4, test mapping in [07-verification.md](07-verification.md).

## Change log

| Version | Date | Change |
|-|-|-|
| 0.1 | 2026-11-28 | first tentative decisions and gates |
| 1.0-draft | 2026-11-28 | full spec split into parts 01-12; datasets changed to COCO (training) and Open Images (crops) (ADR-004); MobileCLIP scoring replaced with VLM held-out detection (ADR-008); causal readout fixed to DINOv2's linear head (ADR-007, ADR-010); per-level top-k slots (ADR-014); head split into ANE encoder + CPU top-k after spike A (ADR-018, ADR-019); layer-11 spare SAE in R1 after spike B (ADR-020); spike results added |
| 1.1-draft | 2026-11-28 | fixes from two independent reviews (`docs/reviews/`). Blocker: encoder token-assembly order corrected to DINOv2's (registers inserted after the position embedding). Owner facts and decisions logged as ADR-021 to ADR-037: official Devpost rules and rubric names, question 1 and RISK-15 closed (ADR-021); unsigned Mac zip and iPhone reinstall before capture (ADR-022); early validation in R1 and layer choice at M1 (ADR-023); exact Spotlight and ablation from `z` columns, causal view on the frozen frame (ADR-024); control matched on mass and spread with a random-direction fallback, SC9 as effect size, SC9b (ADR-025); zoom criterion SC12, level-aware rail, RISK-17 (ADR-026); Mac target as the phone layout from w1 (ADR-027); video skeleton in week 2, ablation cold open, gallery (ADR-028); day-sized cut tiers (ADR-029); visual-direction checkpoint (ADR-030); offscreen snapshot renderer (ADR-031); 80 px thumbnails (ADR-032); hard-negative scoring and SC6b (ADR-033); simplifications (ADR-034); Open Images caveat and owner-photo fallback (ADR-035); pinned `classes.json` (ADR-036); owner photos by 12/2 (ADR-037). Also: slot overflow metric and provisional slots (RISK-18), SC13 classifier agreement, budgets at the 20 fps floor, licensing text corrected (COCO terms, Open Images no-warranty, DINOv2 NOTICE, WordNet), citations corrected. |
| 1.2-draft | 2026-11-28 | fixes from the round-2 review (`docs/reviews/2026-11-28-round2-fable-5-2.json`). Owner decisions: `featureSum` and `featureCount` encoder outputs in contract v1 for exact control matching (ADR-038); on an SC1 failure R1 trains layers 9, 10 and 11 and the 196 input may be taken directly (ADR-039); 3-4 owner photos committed as named-top-1 fixtures, tests skip until then (ADR-040); committed synset mapping with source URL and hash (ADR-041); stub handoff through the main checkout's `artifacts/`, ml stubs first, host-less app tests (ADR-042). Also: interim-catalog eligibility for rail, Map and inspector; w1-ml task order (stub 11/30, T9a/T9b split, R1 as one session with export and parity on the Mac afterwards); staged SC10 allowlist; colour-probe via a fixture frame and expected residual; `thumbTiers` in the catalog; SC5 sampling floor; cut-by dates and the still-cuttable-in-M3 list; later-week ordering slips; stale section references. |
| 1.2.1-draft | 2026-11-28 | w1 implementation feedback: `Preprocessor` uses vImage high-quality (Lanczos5) resampling (05 section 2); Mac shows every camera mirrored in w1 (AVFoundation reports no position on macOS); the w1 app shows a temporary start panel until S0 lands in w2. |
| 1.2.2-draft | 2026-11-29 | owner approved visual direction A "Instrument" (ADR-043); B kept only in the `work/app` history. |
| 1.2.3-draft | 2026-11-29 | owner approved GPU work with a $7 cap: one combined R1+R2 rental started before the 12/2 device check (ADR-044); conductor-run spend watchdog (ADR-045); week-1 branches merged. |
| 1.3-draft | 2026-11-29 | R1+R2 done in one rental ($2.13 of the $7 cap): SC3, SC4 and SC12 pass at layers 10 and 11; SC9 fails (RISK-7, owner decision pending); SC13 0.77 / 0.82 below its 0.85 target; RISK-18 fired, so contract 2 with top-k slots 26/15/7 (ADR-046). |
| 1.3.1-draft | 2026-11-29 | w2-app feedback recorded: scores kept warm for all groups, Off enter ratio 1.0, rail bars relative to the strongest member, in-layout inspector panel, SwiftUI patch outline, chips grow in their own slot (05 sections 4-5, 01 F4). |
| 1.4-draft | 2026-11-29 | SC9 rule: feature chosen by activation x gradient of the predicted class, plus SC9b on demo features (ADR-047); layer 11 confirmed for M1 (ADR-048); week-2 branches merged. |
| 1.4.1-draft | 2026-11-29 | SC9 re-run on the Mac under ADR-047 passes (layer 11: share 0.986, margin 0.143); residual slot overflow at 26/15/7 accepted for now (ADR-049). |
| 1.5-draft | 2026-11-29 | visual v2 (ADR-050): dark instrument capture screen, dot-matrix Map, glow + contour + callout Spotlight, readout-strip rail, tick-scale level control, amber accent only, HUD off in Release (01 sections 7-8, 05 sections 4 and 9). |
