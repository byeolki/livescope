# 08 Demo video, writeup, README

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Submission needs a public repo, a 2-3 minute demo video on YouTube or Vimeo, and a written description (only public source found: https://www.startupgrantsindia.com/arbiter-hacks-v1; [verify against the official page, see Open questions in 09-schedule.md](09-schedule.md)).

## 1. Video (2:30 target, hard max 3:00)

Recorded with the phone's own screen recording plus a second camera filming the phone and scene for two shots. Edited in Remotion per the owner's film rules (white stage, real app screens, flat camera, big plain captions). No voice-over required; captions carry the story. Every number on screen is live app output from the take, not added in editing.

| # | Time | Shot | Caption (draft) | Rubric |
|-|-|-|-|-|
| 1 | 0:00-0:10 | Phone in hand pointed at a desk; overlay appears | "What does a vision model actually look at?" | Demo |
| 2 | 0:10-0:25 | Screen recording: Map mode on a desk scene, rail chips updating | "LiveScope runs DINOv2 and a sparse autoencoder on the iPhone, live." | Technical |
| 3 | 0:25-0:40 | Close-up of HUD: fps and model ms | "8,192 features. 30 fps. All on device." (real HUD numbers) | Technical |
| 4 | 0:40-1:05 | Tap a patch, inspector opens with labels and example crops | "Tap any patch to see which features fire there." | Completeness |
| 5 | 1:05-1:30 | Level control Coarse -> Mid -> Fine on the same patch | "Matryoshka levels: the same patch, from coarse to fine." | Originality |
| 6 | 1:30-2:05 | Causal view: ablate a feature, readout drops, control row stays | "Remove a feature and the model's own answer changes. A random one does not." | Originality, technical |
| 7 | 2:05-2:20 | Feature browser search, Find in camera | "Every feature is labelled and checked against held-out examples." | Polish |
| 8 | 2:20-2:30 | Mac app with webcam, then wordmark + repo URL | "Also on Mac. Code and numbers: github.com/<repo>" | Demo |

Shot list for capture day (w4): 3 scenes prepared in w3 (desk with keyboard and mug, a pet or plush toy, a kitchen or street scene), phone on a stand plus handheld takes, screen recording at 60 fps, second camera 4K for shots 1 and 8. Preview renders as stills first; the full render waits for the owner's yes.

## 2. Writeup outline (submission text, ~800-1,200 words)

1. What it is (2 sentences) and a GIF.
2. Why it matters: interpretability tools are offline notebooks; this makes features tangible on a phone.
3. How it works: diagram from [02-architecture.md](02-architecture.md); backbone, layer 10, Matryoshka BatchTopK SAE 384 -> 8,192, fused Core ML head with in-graph top-k, tail for causal readout.
4. What we built during the hackathon (everything; list of components), and what we used (DINOv2 weights, COCO, Open Images, Qwen3-VL) with licences.
5. Numbers: SAE EV per level, L0, dead; parity; on-device latency and fps (from the owner's device check); label accuracy from hand review; causal specificity.
6. Matryoshka zoom and causal demo explained, with limits.
7. What did not work or was cut, and future work.
8. How to try it (Mac app, CLI, video).

## 3. README plan (for judges who cannot run the iPhone app)

Top of README, in order:
1. One-line description, the video link, a 10 s GIF of the live view.
2. "Try it without an iPhone": (a) Mac app download from the GitHub Release [owner decides signing, see Open questions], (b) still-image CLI: `uv run livescope demo-image photo.jpg --out overlay.png` produces the overlay, top features and causal readout for any photo, (c) screenshots of every screen.
3. Results table with the measured numbers and where they come from (links to `metrics.json`, review CSV summary, causal eval, device-check reports in `docs/plans/*.report.md`).
4. How it works (short), then build instructions for the app and the ML pipeline (runbook link).
5. Credits and licences (from [12-licensing.md](12-licensing.md)), and the statement that all code was written during the hackathon.
