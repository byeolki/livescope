# 09 Schedule, milestones, cut order

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Dates are KST. Assumption: about 4 hours a day of agent supervision by the owner, two standing workers (livescope-ml, livescope-app) running in parallel, and the conductor merging and reporting.

## 1. Milestones

| Milestone | Dates | Exit criteria | Plans |
|-|-|-|-|
| M0 Design frozen | 11/28-11/29 | independent review done, findings resolved, owner approves | conductor |
| M1 Pipeline and gates | 11/29-12/5 | SC1 (stub model, same graph and size as the real one) measured on device; SC3 passes; real SAE trained with SC4 passing; app shows the live overlay of one feature with HUD | [w1-ml](../plans/livescope-w1-ml.md), [w1-app](../plans/livescope-w1-app.md) |
| M2 Features | 12/6-12/12 | catalog with labels and confidence; SC5/SC6 from owner review; SC9 offline number; app has rail, Map, inspector, browser, detail, level control and all S1-S4 states with snapshots | [w2-ml](../plans/livescope-w2-ml.md), [w2-app](../plans/livescope-w2-app.md) |
| M3 Causal, Mac, polish | 12/13-12/17 | S5 live on device; Mac target runs; Settings/About/Intro; stabiliser tuned (SC7/SC8); every state snapshotted (SC10); size (SC11); final release artefacts | [w3-ml](../plans/livescope-w3-ml.md), [w3-app](../plans/livescope-w3-app.md) |
| M4 Ship | 12/18-12/21 14:00 | video, writeup, README, release assets, repo public, submitted | [w4-ship](../plans/livescope-w4-ship.md) |

## 2. Day plan

| Date | livescope-ml | livescope-app | conductor / owner |
|-|-|-|-|
| 11/29 Sun | w1-ml T1-T2 scaffold, backbone | w1-app T1-T2 scaffold, core types | design review fixes; owner approves design |
| 11/30 Mon | T3 streaming, T4 SAE | T3 camera + preprocess | merge scaffolds |
| 12/1 Tue | T5 train loop + resume | T4 engine + HUD on stub | |
| 12/2 Wed | T6 eval, T7 export + parity, stub set | T5 Metal frame + spotlight; T6 sample photos | first device install (owner, 15 min) |
| 12/3 Thu | T8 runbook; GPU rental R1 (owner approves): train 200M tokens | T7 snapshot infra, contract tests | owner starts R1 per runbook or approves the worker to |
| 12/4 Fri | R1: eval, export real models (layer 10 and spare layer 11) | swap in real models; device check | device check script: SC1/SC2 (owner, 15 min) |
| 12/5 Sat | buffer; w1 report | buffer; w1 report | M1 gate review; go/no-go per [10-risks.md](10-risks.md) |
| 12/6-12/7 | w2-ml T1-T3 stats, crops, labeller | w2-app T1-T3 catalog, stabiliser, rail + Map | merge w1 |
| 12/8 Tue | GPU rental R2: stats, labels, scoring, causal eval | T4-T5 inspector, level control | |
| 12/9 Wed | review sheet, bundle | T6 browser, detail | |
| 12/10 Thu | review score, demo-image CLI | T7 states + snapshots | owner fills review CSV (~45 min) |
| 12/11 Fri | bundle with confidence thresholds | real catalog in app; debug log export | device check (owner, 15 min) |
| 12/12 Sat | buffer; w2 report | buffer; w2 report | M2 review |
| 12/13-12/14 | w3-ml demo features, manual labels; R3 retrain only if a fallback trigger fired | w3-app T1-T2 causal engine + S5 | owner shoots 12 sample photos |
| 12/15 Tue | final release set, attributions | T3-T4 Mac target | |
| 12/16 Wed | README numbers, writeup figures | T5-T6 Settings/About/Intro, stabiliser tuning from logs | device check (owner, 20 min) |
| 12/17 Thu | buffer | T7 accessibility, size, final snapshots | M3 review, code freeze for features |
| 12/18 Fri | - | bug fixes only | video capture (owner, ~2 h) |
| 12/19 Sat | - | bug fixes only | video edit, stills for approval; writeup; code freeze 18:00 |
| 12/20 Sun | - | - | full render after owner yes; README; release assets; repo public; submit by 22:00 |
| 12/21 Mon | - | - | buffer until 14:00 deadline |

Buffers: half-days on 12/5 and 12/12, all of 12/17 for features, and 16 hours between the planned submission and the deadline.

## 3. GPU rentals (each needs the owner's approval)

| Rental | When | Work | Expected hours | Expected cost |
|-|-|-|-|-|
| R1 | 12/3-12/4 | download COCO (~38 GB), train layer 10 and spare layer 11 (200M tokens each), eval, export check | <= 4 h (spike B: training 11-30 min per SAE; setup and download dominate) | <= $5 at ~$0.5-1.1/h (https://getdeploying.com/gpus/nvidia-rtx-5090) |
| R2 | 12/8 | stats, crops, labelling, scoring, causal eval | <= 4 h | <= $5 |
| R3 (contingency) | 12/13-12/14 | only if R1 and R2 have ended and a fallback needs a retrain or relabel | <= 4 h | <= $5 |

Hours come from the spike B and C reports. Offer filter from spike B: >= 16 vCPUs, >= 64 GB RAM, >= 150 GB NVMe, >= 1 Gbps download. The runbook ([ml/README.md] from w1-ml) has exact commands; the worker prepares it, the owner (or the worker, after the owner says go) starts the instance.

## 4. Cut order

Already out of scope: multiple backbones, layer switching, on-device text search, steering. If the schedule slips, cut in this order (first = first to go). Each cut also removes its code, UI, copy and docs.

1. Mac drag-and-drop and "Open Image..." (webcam and sample photos stay).
2. VoiceOver rotor patch cursor (labels and hints stay).
3. Hold-to-compare in S5.
4. Level filter in S3 (search stays).
5. Strong stabilisation preset (Off and Normal stay).
6. Held-out detection scoring: show VLM labels with `consistency >= 4` and the owner-checked demo labels only.
7. Mac target entirely (video, CLI and screenshots carry the "can't install" judges).

Never cut: live overlay with HUD, tap inspector, Matryoshka levels, causal ablation with its matched control, the designed empty/error/permission states, the README numbers.

## 5. Open questions for the owner

Numbered, each with the default the plan uses until answered:

1. Deadline and rules: the only public page found (https://www.startupgrantsindia.com/arbiter-hacks-v1) lists 14 Sep - 15 Nov 2026 and no judging weights, while CLAUDE.md says 2026-12-21 14:00 KST with 35/25/25/15. Default: the repo's date and weights, as the owner stated them.
2. Approve GPU rentals R1 and R2 (and R3 only if a fallback trigger fires), up to $15 in total. Default: ask at each rental; nothing starts without a yes.
3. Mac app distribution: Developer ID signing and notarisation with the owner's Apple Developer account, or an unsigned zip with "right-click, Open" instructions. Default: notarised if the account exists.
4. Publish the release set (models + catalog, ~100 MB) as a GitHub Release asset at M4. Default: yes, at M4.
5. Make the repo public at submission. Default: yes, 12/20.
6. The owner shoots 12 sample and demo photos (desk, pet or plush, kitchen or street) by 12/13. Default: yes; fallback Open Images photos with attribution.
7. TestFlight for judges. Default: no (external testing needs Beta App Review and invitations; not worth the risk).
8. Owner time: review CSV ~45 min on 12/10; device checks ~15-20 min on 12/2, 12/4, 12/11, 12/16; video capture ~2 h on 12/18. Default: as scheduled.
9. Repository licence: MIT. Default: MIT (legal text, so it waits for the owner's yes before the repo goes public).
