# 09 Schedule, milestones, cut order

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Dates are KST; deadline 2026-12-21 14:00 KST (official rules, https://arbiter-hacks-v1.devpost.com/, ADR-021). Assumption: about 4 hours a day of agent supervision by the owner, two standing workers (livescope-ml, livescope-app) running in parallel, one short-lived video worker in week 2, and the conductor merging and reporting.

Principle (ADR-023): every never-cut claim is first measured as soon as its inputs exist. All of SC5, SC9 and SC12 need only the R1 checkpoints, so they are measured for both trained layers by the M1 gate on 12/5, and the app gets a real (interim) catalog on 12/6.

## 1. Milestones

| Milestone | Dates | Exit criteria | Plans |
|-|-|-|-|
| M0 Design frozen | 11/28-11/29 | two independent reviews done (2026-11-28), findings resolved, owner approves | conductor |
| M1 Pipeline and early validation | 11/29-12/5 | SC1 on device with stub models (12/2) and real models (12/4); SC3; SC4 for both layers; SC5, SC9, SC12, SC13 and slot overflow for both layers; layer chosen; slot layout confirmed or contract 2 issued; interim catalog built; app shows the live overlay with HUD on iOS and Mac; visual direction approved | [w1-ml](../plans/livescope-w1-ml.md), [w1-app](../plans/livescope-w1-app.md) |
| M2 Features | 12/6-12/12 | labelled catalog with confidence; SC6, SC6b, SC9b; app has rail (level-aware), Map, inspector, browser, detail, level control and all S1-S4 states snapshotted; Mac unsigned-zip dry run; video skeleton with placeholder footage; first rehearsal capture | [w2-ml](../plans/livescope-w2-ml.md), [w2-app](../plans/livescope-w2-app.md), [w2-video](../plans/livescope-w2-video.md) |
| M3 Causal and polish | 12/13-12/17 | S5 on device (frozen and live); Settings/About/Intro; stabiliser tuned (SC7/SC8); every state snapshotted (SC10); size (SC11); final release set and gallery; second rehearsal; iPhone reinstalled for capture | [w3-ml](../plans/livescope-w3-ml.md), [w3-app](../plans/livescope-w3-app.md) |
| M4 Ship | 12/18-12/21 14:00 | video, writeup, README, release assets, repo public, submitted | [w4-ship](../plans/livescope-w4-ship.md) |

## 2. Day plan

| Date | livescope-ml | livescope-app | conductor / owner |
|-|-|-|-|
| 11/29 Sun | w1-ml T1-T2 scaffold, backbone | w1-app T1 scaffold with iOS and Mac targets, T2 core types | design approved; plans sent |
| 11/30 Mon | T3 streaming, T4 SAE | T3 camera + preprocess | merge scaffolds |
| 12/1 Tue | T5 train, T6 eval (incl. slot overflow, agreement) | T4 engine + HUD on stub | |
| 12/2 Wed | T7 export + parity, stub set; T8 Open Images subset listing, stats, crops, review sheets, causal, zoom-check (CPU tests) | T5 Metal + offscreen renderer; T6 visual-direction stills | owner: first device install (SC1 with stub; gates R1), visual-direction review, 6-12 rough demo-scene photos |
| 12/3 Thu | T9 runbook; R1 (owner approves, only after the 12/2 SC1 result): train both layers | T7 states + snapshot mechanism; T8 artefacts and contract tests | owner approves and starts R1 per runbook, or lets the worker start it |
| 12/4 Fri | R1: eval, Open Images subset stats and crops, SC9, SC12, unlabelled sheets, export both layers, interim catalogs | swap in real models; Mac smoke build | device check: SC1/SC2 with real models (owner, 15 min) |
| 12/5 Sat | w1 report; buffer | w1 report; buffer | M1 gate: owner fills 2 x 50 unlabelled rows (~30 min), reads SC9/SC12/demo-image; layer and slots decided |
| 12/6 Sun | w2-ml T1 full Open Images listing, T2 labeller | w2-app T1-T2 catalog (interim, real data), stabiliser | merge w1; contract 2 if slots change |
| 12/7 Mon | T3 scoring with hard negatives | T3 rail + Map | |
| 12/8 Tue | R2 (owner approves): full stats, labels, scoring, SC9b | T4 inspector, T5 level control | |
| 12/9 Wed | T5 labelled review sheet, T6 bundle | T6 browser, detail; Mac unsigned-zip dry run | start w2-video worker (12/9-12/12) |
| 12/10 Thu | T7 review score, threshold | T7 states + snapshots | owner fills labelled review CSV (~45 min) |
| 12/11 Fri | labelled catalog | real catalog in app; HUD counters | device check + rehearsal capture 1 + screen-recording fps check (owner, 30 min) |
| 12/12 Sat | buffer; w2 report | buffer; w2 report | M2 review; video skeleton reviewed as stills |
| 12/13 Sun | w3-ml T1 demo candidates, manual labels | w3-app T1 causal engine | owner: optional re-shoot of final sample photos |
| 12/14 Mon | T2 final bundle | T2 S5 frozen + live | |
| 12/15 Tue | T3 sample-photo fixtures, T4 gallery | T3 Settings/About/Intro | |
| 12/16 Wed | T5 results.md, figures | T4 stabiliser tuning from HUD counters | device check + rehearsal capture 2 incl. causal; voice-over decision (owner, 40 min) |
| 12/17 Thu | buffer | T5 accessibility, size, final snapshots | M3 review, feature freeze; owner reinstalls the iPhone build (provisioning) |
| 12/18 Fri | figures on request | bug fixes only | video capture (owner, ~2 h) |
| 12/19 Sat | - | bug fixes only | video edit, stills for approval; writeup; code freeze 18:00 |
| 12/20 Sun | - | - | full render after owner yes; README; release assets; repo public; submit by 22:00 |
| 12/21 Mon | - | - | buffer until 14:00 deadline |

Buffers: half-days on 12/5 and 12/12, all of 12/17 for features, and 16 hours between the planned submission and the deadline.

## 3. GPU rentals (each needs the owner's explicit approval; nothing paid starts without it)

| Rental | When | Work | Expected hours | Expected cost |
|-|-|-|-|-|
| R1 | 12/3-12/4, after the 12/2 SC1 device result | download COCO (~38 GB) and the 5,500-image Open Images subset; train layer 10 and the spare layer 11 (or 9 and 10 if SC1 failed), 200M tokens each; eval; subset stats and crops; SC9; SC12; unlabelled sheets; export both; interim catalogs | <= 5 h (spike B: training 11-30 min per SAE; setup and downloads dominate) | <= $6 at ~$0.5-1.1/h (https://getdeploying.com/gpus/nvidia-rtx-5090) |
| R2 | 12/8 | full Open Images val stats and crops, labels, scoring, SC9b for the chosen layer | <= 4 h | <= $5 |
| R3 (contingency) | 12/13-12/14 | only if a fallback needs a retrain or relabel after R1 and R2 ended | <= 3 h | <= $4 |

Total <= $15. Offer filter: >= 16 vCPUs (JPEG decode paces extraction, spike B), >= 64 GB RAM, >= 1 Gbps download, >= 150 GB NVMe. The disk figure is derived for this design: COCO zips 38 GB + extracted ~40 GB + Open Images subset ~2 GB (full val in R2 [verify size]) + an optional cached-activation set for reruns (241k images x 128 patches x 768 B, ~23 GB) + weights, checkpoints and environment ~20 GB, about 125 GB. Spike B's 250 GB was sized for ImageNet. The runbook (`ml/README.md`, w1-ml T9) has exact commands; the worker prepares it, the owner (or the worker, after the owner says go) starts the instance and destroys it at the end.

## 4. Cut tiers

Already out of scope: multiple backbones, layer switching, on-device text search, steering, a bespoke Mac layout, Mac still-image input, a Mac camera picker, user-selectable stabiliser presets, debug-log export, per-crop long-press attribution, bit-identical training resume (ADR-027, ADR-034).

If a milestone exit slips by more than a day, cut the next whole tier the same evening and re-plan (RISK-14). Each cut also removes its code, UI, copy and docs.

| Tier | Item | Saves (agent-days) |
|-|-|-|
| A (~2 d) | VoiceOver rotor patch cursor (labels and hints stay) | 0.5 |
| A | Hold-to-compare in S5 | 0.5 |
| A | S5 live mode (keep the frozen readout and "Go live" becomes plain live view) | 0.5 |
| A | S3 level filter (search stays) | 0.25 |
| A | Full-image outline grids in G0/G1 labelling prompts | 0.25 |
| B (~2.5 d) | S3 browser, search and "Find in camera" (S4 stays reachable from the inspector and the rail) | 1.0 |
| B | Held-out detection scoring: show VLM labels with `consistency >= 4` and the owner-checked demo labels only | 0.5 |
| B | S0 intro (first launch goes straight to S1 with a one-line explainer) | 0.5 |
| B | SC9b related-versus-unrelated evaluation (SC9 stays) | 0.5 |
| C (~1.5 d) | Mac target (video, gallery, CLI and screenshots carry the judges who cannot install) | 1.5 |

Untouchable: the live overlay with HUD, the tap inspector, the causal demo with its control (frozen readout at minimum), the Matryoshka zoom, the video.

## 5. Open questions for the owner

Answered on 2026-11-28 (owner): rules and deadline from the Devpost page (former question 1, ADR-021); no Developer ID, so the Mac build ships as an unsigned zip (former question 3, ADR-022); a public repo is required and a GitHub Release asset for models and catalog is fine (former questions 4 and 5); 6-12 rough demo-scene photos by 12/2 (former question 6, ADR-037).

Still open, each with the default the plan uses until answered:
1. Approve GPU rentals R1 (after the 12/2 device result) and R2, and R3 only if a fallback fires, up to $15 in total. Default: ask at each rental; nothing starts without a yes.
2. TestFlight for judges. Default: no (external testing needs Beta App Review and invitations).
3. Owner time: photos and first device install on 12/2; device checks ~15-40 min on 12/2, 12/4, 12/11, 12/16; M1 unlabelled review ~30 min on 12/5; labelled review ~45 min on 12/10; iPhone reinstall on 12/17; video capture ~2 h on 12/18. Default: as scheduled.
4. Repository licence: MIT. Default: MIT (legal text, so it waits for the owner's yes before the repo goes public).
