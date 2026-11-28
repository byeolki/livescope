# 09 Schedule, milestones, cut order

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Dates are KST; deadline 2026-12-21 14:00 KST (official rules, https://arbiter-hacks-v1.devpost.com/, ADR-021). Assumption: about 4 hours a day of agent supervision by the owner, two standing workers (livescope-ml, livescope-app) running in parallel, one short-lived video worker in week 2, and the conductor merging and reporting.

Principle (ADR-023): every never-cut claim is first measured as soon as its inputs exist. All of SC5, SC9 and SC12 need only the R1 checkpoints, so they are measured for both trained layers by the M1 gate on 12/5, and the app gets a real (interim) catalog on 12/6.

## 1. Milestones

| Milestone | Dates | Exit criteria | Plans |
|-|-|-|-|
| M0 Design frozen | 11/28-11/29 | two independent reviews done (2026-11-28), findings resolved, owner approves | conductor |
| M1 Pipeline and early validation | 11/29-12/5 | SC1 on device with stub models (12/2) and real models (12/5); SC3; SC4 for both layers; SC5, SC9, SC12, SC13 and slot overflow for both layers; layer chosen; slot layout confirmed or contract 2 issued; interim catalog built; app shows the live overlay with HUD on iOS and Mac; visual direction approved | [w1-ml](../plans/livescope-w1-ml.md), [w1-app](../plans/livescope-w1-app.md) |
| M2 Features | 12/6-12/12 | labelled catalog with confidence; SC6, SC6b, SC9b; app has rail (level-aware), Map, inspector, browser, detail, level control and all S1-S4 states snapshotted; Mac unsigned-zip dry run; video skeleton with placeholder footage; first rehearsal capture | [w2-ml](../plans/livescope-w2-ml.md), [w2-app](../plans/livescope-w2-app.md), [w2-video](../plans/livescope-w2-video.md) |
| M3 Causal and polish | 12/13-12/17 | S5 on device (frozen and live); Settings/About/Intro; stabiliser tuned (SC7/SC8); every state snapshotted (SC10); size (SC11); final release set and gallery; second rehearsal; iPhone reinstalled for capture | [w3-ml](../plans/livescope-w3-ml.md), [w3-app](../plans/livescope-w3-app.md) |
| M4 Ship | 12/18-12/21 14:00 | video, writeup, README, release assets, repo public, submitted | [w4-ship](../plans/livescope-w4-ship.md) |

## 2. Day plan

| Date | livescope-ml | livescope-app | conductor / owner |
|-|-|-|-|
| 11/29 Sun | w1-ml T1 scaffold, T2 backbone | w1-app T1 scaffold with iOS and Mac targets and host-less tests, T2 core types | design approved; plans sent |
| 11/30 Mon | T3 SAE module, T4 export + stub set to the shared `artifacts/stub/` (end of day), synset TSV | T3 artefacts and test wiring (finished when the stub lands), T4 capture + preprocess | merge scaffolds |
| 12/1 Tue | T5 streaming, T6 train | T4 colour/preprocessing test on the stub fixture frame, T5 engine + HUD | |
| 12/2 Wed | T7 eval, T8 parity; `stub-196` the same day if SC1 fails | T6 Metal + offscreen renderer, T7 visual-direction stills; T9 stub-install check script for the owner | owner: device install with the stub (SC1; gates R1), visual-direction review, 6-12 rough photos with expected classes for 3-4 |
| 12/3 Thu | T9a Open Images subset, stats, crops, interim bundle, unlabelled sheet; commit owner fixtures | T8 S1 states, snapshots, staged allowlist | |
| 12/4 Fri | T9b causal, zoom-check, demo-image; T10 runbook; R1 starts in the evening if all tests pass and the owner approves | Mac smoke build; T9 real-model and Mac check script for 12/5 | owner approves R1 |
| 12/5 Sat | R1 ends (one continuous session, <= 5 h); on the Mac: export, parity, compute plan, demo-image, review sheets, interim bundles; w1 report | swap in real models; w1 report | device check with real models + Mac webcam check (owner, 20 min); M1 gate: owner fills the unlabelled rows (~30 min), reads SC9/SC12/demo-image; layer and slots decided |
| 12/6 Sun | w2-ml T1 full Open Images listing, T2 VLM grids | w2-app T1-T2 catalog (interim, real data), stabiliser | merge w1; contract 2 if slots change |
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

## 3. GPU rentals (owner-approved 2026-11-29 with a hard cap, ADR-044)

Credit $8.29, auto top-up off, total spend cap $7.00 (credit never below $1.29). The conductor's watchdog enforces the cap (ADR-045).

| Rental | When | Work | Expected hours | Expected cost |
|-|-|-|-|-|
| R1+R2 (one session) | 2026-11-29, right after the week-1 merge | downloads (COCO ~38 GB, Open Images val, Qwen3-VL-8B 17.5 GB); train layers 10 and 11 (200M tokens each, from one shared extraction pass when possible); eval; stats and crops; SC9; SC12; then VLM labels and scoring for both layers if the projected spend allows, else for the layer the metrics favour; copy everything back; destroy | about 4-6 h | about $3-5, never above the cap |
| R3 (contingency) | only on a fallback trigger, and only within the remaining cap | retrain or relabel | as remaining budget allows | <= cap minus spent |

The 12/2 device check still runs; if it fails SC1, the RISK-1 ladder applies (196 input first) and a retrain at 196 would need R3 within the remaining cap. The runbook (`ml/README.md`) has the exact commands.

## 4. Cut tiers

Already out of scope: multiple backbones, layer switching, on-device text search, steering, a bespoke Mac layout, Mac still-image input, a Mac camera picker, user-selectable stabiliser presets, debug-log export, per-crop long-press attribution, bit-identical training resume (ADR-027, ADR-034).

If a milestone exit slips by more than a day, cut the next whole tier the same evening and re-plan (RISK-14). Each cut also removes its code, UI, copy and docs.

| Tier | Item | Saves (agent-days) | Cut by (before the work starts) |
|-|-|-|-|
| A (~2 d) | VoiceOver rotor patch cursor (labels and hints stay) | 0.5 | 12/16 |
| A | Hold-to-compare in S5 | 0.5 | 12/13 |
| A | S5 live mode (keep the frozen readout; "Go live" becomes plain live view) | 0.5 | 12/13 |
| A | S3 level filter (search stays) | 0.25 | 12/8 |
| A | Full-image outline grids in G0/G1 labelling prompts | 0.25 | 12/7 |
| B (~2.5 d) | S3 browser, search and "Find in camera" (S4 stays reachable from the inspector and the rail) | 1.0 | 12/8 |
| B | Held-out detection scoring: show VLM labels with `consistency >= 4` and the owner-checked demo labels only | 0.5 | 12/7 |
| B | S0 intro (first launch goes straight to S1 with a one-line explainer) | 0.5 | 12/14 |
| B | SC9b related-versus-unrelated evaluation (SC9 stays) | 0.5 | 12/7 |
| C (~0.5 d) | Mac target: the remaining Mac-only work (unsigned-zip dry run, packaging, Mac checks); the target itself exists from w1 | 0.5 | 12/16 |

After a cut-by date the item is built, and cutting it saves little. Still cuttable in M3 (after 12/12), about 2 agent-days: S5 live mode, S0 intro, the VoiceOver rotor, hold-to-compare, the About diagram (0.25 d), Mac zip packaging (0.25 d).

Untouchable: the live overlay with HUD, the tap inspector, the causal demo with its control (frozen readout at minimum), the Matryoshka zoom, the video.

## 5. Open questions for the owner

Answered on 2026-11-28 (owner): rules and deadline from the Devpost page (former question 1, ADR-021); no Developer ID, so the Mac build ships as an unsigned zip (former question 3, ADR-022); a public repo is required and a GitHub Release asset for models and catalog is fine (former questions 4 and 5); 6-12 rough demo-scene photos by 12/2 (former question 6, ADR-037).

Still open, each with the default the plan uses until answered:
1. Approve GPU rentals R1 (after the 12/2 device result; planned for the evening of 12/4) and R2, and R3 only if a fallback fires, up to $15 in total. Default: ask at each rental; nothing starts without a yes.
2. TestFlight for judges. Default: no (external testing needs Beta App Review and invitations).
3. Owner time: photos and first device install on 12/2; device checks ~15-40 min on 12/2, 12/5 (with the Mac webcam check), 12/11, 12/16; M1 unlabelled review ~30 min on 12/5; labelled review ~45 min on 12/10; iPhone reinstall on 12/17; video capture ~2 h on 12/18. Default: as scheduled.
4. Repository licence: MIT. Default: MIT (legal text, so it waits for the owner's yes before the repo goes public).
5. SC9 failed at both layers in R1 (share 0.52, median margin about 0.001; top-mass f is a broad G0 feature in about 90% of images). Pick the measurement rule: (a) choose f by its effect on the predicted class (activation x gradient of p_c), (b) restrict f and the control to G1/G2, (c) judge on the curated demo features as SC9b does. Default (conductor recommendation): (a) plus (c), keeping the 80% gate; the demo choreography already ablates hand-picked object features.
6. Layer for M1: layer 11 is tentatively favoured by the numbers (EV_8192 0.835 vs 0.820, SC13 0.816 vs 0.766, more shown labels); it leaves one causal tail block instead of two (ADR-003). Default: confirm at the 12/5 gate together with SC5.
