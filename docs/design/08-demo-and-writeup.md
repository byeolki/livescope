# 08 Demo video, writeup, README, gallery

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)).

Submission requirements, from the official rules page https://arbiter-hacks-v1.devpost.com/ (owner-confirmed, ADR-021): deadline 2026-12-21 14:00 KST; a public repository; a 2-3 minute demo video on YouTube or Vimeo; a writeup covering what it does, how you built it and what you would do next. Judging: Technical Execution 35, Innovation & Originality 25, Completeness & Polish 25, Presentation & Demo Clarity 15. The rules say nothing about the build-period start, pre-existing work or release assets; our build start is the first commit (2026-11-28), and models and catalog ship as a GitHub Release asset. The README must state the attribution of datasets and pretrained weights.

## 1. Video (2:30 target, hard max 3:00)

Most judges will see the video instead of the app, so it carries evidence for all four criteria (ADR-028). Recorded with the phone's own screen recording plus a second camera filming the phone and scene for two shots. Edited in Remotion per the owner's film rules (white stage, real app screens, flat camera, big plain captions). Captions carry the story; an optional short voice-over by the owner is decided at the 12/16 rehearsal. Every number on screen is live app output from the take, not added in editing.

| # | Time | Shot | Caption (draft) | Rubric |
|-|-|-|-|-|
| 1 | 0:00-0:20 | Cold open: frozen frame of a keyboard, Ablate pressed, "computer keyboard" drops while the control row stays | "Remove one feature and the model's answer changes. That's what LiveScope shows, live, on a phone." | Innovation, Presentation |
| 2 | 0:20-0:40 | Phone in hand on a desk; Map mode appears, rail chips update | "LiveScope runs DINOv2 and our own sparse autoencoder on the iPhone, every frame." | Technical |
| 3 | 0:40-1:00 | Tap a patch, inspector opens with labels and example crops | "Tap any patch to see which features fire there." | Completeness |
| 4 | 1:00-1:25 | Level control Coarse -> Mid -> Fine on the same patch | "Matryoshka levels: the same patch, from coarse to fine." | Innovation |
| 5 | 1:25-2:05 | Causal view in full: frozen, three rows with the control, then Go live | "A comparable feature removed at the same time barely matters. The model really uses this one." | Innovation, Technical |
| 6 | 2:05-2:10 | Numbers card (5 s): model ms and fps from the take, SAE EV, label accuracy, causal effect size | read from the take and `results.md` | Technical |
| 7 | 2:10-2:20 | Feature detail, Find in camera | "Every label is checked against examples it never saw." | Polish |
| 8 | 2:20-2:30 | Mac app with webcam, then wordmark + repo URL | "Also on Mac. Code, numbers and gallery: github.com/<repo>" | Presentation |

Production plan:
- Week 2 (w2-video, a short-lived worker): Remotion project in `asset/livescope-video/` with stage, captions, timing and the numbers card, using placeholder footage from the Mac build or simulator sample mode.
- Rehearsal captures on the 12/11 and 12/16 device checks (shots 2-4 and 7 need no causal view; shot 1 and 5 from 12/16). The 12/11 check also measures whether iOS screen recording lowers the HUD fps.
- Capture day 12/18 after an iPhone reinstall on 12/17 (development provisioning can expire after 7 days). 3 scenes prepared in w3 (object-centred, original top-1 >= 0.6): keyboard, mug, plush toy or pet. Phone on a stand plus handheld takes, screen recording at 60 fps, second camera 4K for shots 2 and 8.
- Preview renders as stills first; the full render waits for the owner's yes.

## 2. Writeup outline (~800-1,200 words, Devpost structure)

1. What it does: 2 sentences and a GIF; why it matters (interpretability tools are offline notebooks; this makes features tangible on a phone).
2. How we built it: diagram from [02-architecture.md](02-architecture.md); DINOv2 ViT-S/14-reg read at layer 10; Matryoshka BatchTopK SAE 384 -> 8,192 trained by us; three Core ML models (ANE encoder fused with the SAE encoder, CPU top-k, tail for the causal readout) and why the split; labels by Qwen3-VL with held-out scoring; what was built during the hackathon (everything, from the first commit on 2026-11-28) and what we used (DINOv2 weights, COCO, Open Images, Qwen3-VL) with licences.
3. Results: SAE EV per level, L0, dead; parity; on-device latency and fps (from the owner's device check); label accuracy (SC6 and SC6b); causal effect sizes with distribution (SC9, SC9b); classifier agreement (SC13); zoom visibility (SC12).
4. The two ideas explained: Matryoshka zoom and the causal check, with the formula from [06-causal-demo.md](06-causal-demo.md) and the limits.
5. What we'd do next: future work list, what was cut and why.
6. How to try it: gallery, Mac app, CLI, video.

The prior-art claim in G3 is phrased "to our knowledge" and checked with a short search in w4 before the writeup is final.

## 3. README and gallery (for judges who run nothing)

Top of README, in order:
1. One-line description, the video link, 3-4 images from `docs/gallery/`.
2. "See it without an iPhone":
   - (a) `docs/gallery/`, committed and generated by `livescope gallery` from the release set: the owner's sample photos at Coarse, Mid and Fine, each with its top features and the causal table including the control row (~2-3 MB of PNGs).
   - (b) the Mac app: unsigned zip on the GitHub Release; open with right-click > Open, or `xattr -dr com.apple.quarantine LiveScope.app` (ADR-022).
   - (c) the still-image CLI for reproducibility: `uv run livescope demo-image photo.jpg --out overlay.png`.
3. Results table with the measured numbers and where they come from (links to `metrics.json`, `causal.json`, `zoom.json`, the review score summary, device-check reports in `docs/plans/*.report.md`).
4. How it works (short), then build instructions for the app and the ML pipeline (runbook link).
5. Credits and licences (from [12-licensing.md](12-licensing.md)): datasets and pretrained weights with attribution, Google's no-warranty sentence for Open Images, and the statement that all code was written during the hackathon starting 2026-11-28.
