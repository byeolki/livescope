# LiveScope demo video v1: report

- Status: **done (revision 2)**. v1 rendered for the early Devpost submission; not uploaded anywhere. A real-device take can replace the simulator footage later (same scene specs, new clips).
- Worker: `livescope-video` on `work/video` (from main 13d2a02). Commits: 42f5c9d, c36930b, 6d67dba, 2a0025f, 1ac436e, plus the revision-2 commit (cold open and causal shot rebuilt on the #4432 take).
- Plan: [livescope-w2-video.md](livescope-w2-video.md) (structure from [08-demo-and-writeup.md](../design/08-demo-and-writeup.md) section 1), conductor brief of 2026-11-29.

## Output
- Render: `/tmp/livescope-video/livescope-v1.mp4`, 1920x1080, 30 fps, H.264 (CRF 16, yuv420p), no audio track, **127.6 s (2:07.6)**, 54,984,563 bytes (55.0 MB).
- Previous render (revision 1, "dog nose" #1029 take, 2:04.8, 53.4 MB) kept as `/tmp/livescope-video/livescope-v1-1029.mp4`.
- Command: `cd asset/livescope-video && nice -n 10 npx remotion render Film /tmp/livescope-video/livescope-v1.mp4 --concurrency=6 --codec=h264 --crf=16` (6 of 12 cores). No Studio, no browser or player window was opened.
- Silent: no voice-over and no music. Captions only (conductor brief); the owner picks a song later if wanted (film-style rule 21), so the film is not beat-cut.

## Look, and why
White stage from the owner's accepted film style, with the app's always-dark ADR-050 instrument screens floating on it, no device frame, two neutral shadows, flat camera with heavy-head easing, near-black SF Pro captions, SF Mono numbers. Film-style says colour comes only from what is inside the real screens; here that is the dark capture screen with its single amber accent, so the two rules agree. A dark stage would merge with the dark screens and lose the screen edge (and dark stages were among the rounds the owner rejected for the Dadeum film). Brief: `asset/livescope-video/BRIEF.md`.

## Structure and timings (30 fps, 3,828 frames, 2:07.6)

| # | Scene | Time | Source | Captions |
|-|-|-|-|-|
| 1 | Cold open: ablation on the frozen dog, "dog nose" #4432 at Fine, control #470 | 0:00-0:20 | re-recorded `3AblationFrozen.mp4` 18.0 s on (S5 opens 19.4 s), then a still of the same take at 22.0 s | "Remove one feature." / "Without "dog nose", boxer drops: 0.31 → 0.08" / "Without a comparable feature: 0.31 → 0.32" |
| 2 | Title | 0:20-0:24 | - | LiveScope / "The features a vision model uses, patch by patch." |
| 3 | How it works (the one explanatory shot) | 0:24-0:36 | `6Settings.mp4` 8.0 s on (S6 opens 8.96 s), then a still at 11.0 s; camera on the app's About diagram | "How it works." / "DINOv2 reads every patch. Our sparse autoencoder finds the features in it." |
| 4 | Live map at three levels, then car and forks | 0:36-0:57.8 | `1SampleModeLevels.mp4` 10.4-25.4 s and 25.4-32.2 s; level changes at 11.39 / 13.79 / 16.14 / 18.55 / 20.93 / 23.32 s, car 25.57 s, forks 28.91 s | "Every patch." / "Coarse." / "Mid." / "Fine." / "Switch levels any time." / "Any photo, any patch." |
| 5 | Tap inspector and zoom (same patch, Coarse to Fine) | 0:57.8-1:10.8 | `2Inspector.mp4` 8.2-17.0 s (opens 9.15 s, scrolls to Mid/Fine 13.07-16.14 s), then a still at 16.6 s | "Tap a patch." / "See what fires there." / "Same patch, Coarse to Fine." |
| 6 | Causal view in full on the same #4432 take | 1:10.8-1:26.6 | re-recorded `3AblationFrozen.mp4` 9.6-25.4 s (rail tap and Spotlight "dog nose 0.70" 10.21 s, patch 9·7 inspector 13.19 s, Fine group 17.3-18.4 s, S5 19.4 s) | "Tap "dog nose": where it fires." / "Open the patch, ablate it at Fine." / "One feature, subtracted exactly." / "Control: same size, same spread." |
| 7 | Numbers card | 1:26.6-1:33.6 | `src/data/numbers.json` | four figures, below |
| 8 | Browser, detail, Find in camera | 1:33.6-1:48.6 | `5BrowserDetailFind.mp4` 8.6-21.0 s (browser 9.21, search 11.08, detail 16.9-17.2, Find 20.6 s), then a still at 21.0 s | "Browse every labelled feature." / "Each label checked on held-out examples." / "Find it in the camera." |
| 9 | Outro | 1:48.6-1:55.6 | - | LiveScope / github.com/byeolki/livescope / "Code, numbers and gallery" |
| 10 | Credits | 1:55.6-2:07.6 | `src/data/credits.ts` | photo credits, models and data |

Every app scene carries a small "Recorded in the iOS Simulator" line. Scene table: `node tools/scene-table.mjs`. Footage events were measured from the recordings' frame timestamps (ffprobe) and checked on frames.

## Sources of every number
- On the numbers card, all read by `src/data/numbers.ts` from `src/data/numbers.json`, a copy of `ml/results/numbers.json` at ml commit 217b4ea (sha256 `d0c7439d…242321073`, identical to the ml worktree file when rendered); layer 11 (`4addb00fe6ff`, ADR-048); code only rounds:
  - 98.6%: `sc9_attribution_rule.share_feature_beats_control` (0.986), "of 500 images" from `.images`; source `artifacts/4addb00fe6ff/causal.json`.
  - 0.835: `sc4.ev_coco_heldout[2]` (Fine, COCO held-out).
  - 1,244: `labelling.shown_in_catalog`, threshold `catalog_threshold` 0.75.
  - $2.13 and "32 min": `project.gpu_rental_total_cost_usd` (2.126) and `sc4.train_seconds_both_layers` (1901 s).
  - Footnote on the card: "iPhone latency and fps are not measured yet." No phone fps or ms anywhere; no Mac latency shown either.
- Inside the app captures: the app's own output on the simulator (readout probabilities, Δ, labels, label check "84% right", "8,192" in the About diagram). None is typed in editing.
- Cold-open captions: `src/data/ablation.ts` reads `src/data/ablation-take.json`, a copy of `/tmp/livescope-qa/video/3AblationFrozen.json` (the app's readout export for the take: feature #4432, control #470, rows original [0.59, 0.31, 0.05], without feature [0.81, 0.08, 0.07], without control [0.59, 0.32, 0.04]); the boxer row gives "0.31 → 0.08" and "0.31 → 0.32". The same numbers are visible in the recorded readout.
- Hand-typed in captions: none.

## Stills checked
Full 1080p stills of every scene were rendered with `npx remotion still`-equivalent `node tools/stills.mjs` (one bundle, headless, `--no-open` not needed: the Node API opens nothing) and read at full size:
- `/tmp/livescope-video/stills1/`, `/tmp/livescope-video/stills2/`, `/tmp/livescope-video/stills3/` (rounds 1-3), `/tmp/livescope-video/stills4/`, `stills5/` (revision 2 cold open and causal shot), `/tmp/livescope-video/stills-final/` and `/tmp/livescope-video/render2-sheet.png` (frames decoded from the final MP4)
- Full-film pass every 1.5 s: `/tmp/livescope-video/pass/` with sheets `/tmp/livescope-video/pass-a.png`, `pass-b.png`.
Revision 2 fix from the stills: the camera drift (about 9% scale by the end of a long scene) pushed the phone past the right edge in the readout push, so the push moved 40 px left. Revision 1 fixes: captions that crowded or overlapped the phone during pushes (cold open, explainer, levels, inspector), the readout push that touched the frame edge, browser caption timings (the detail opens at 16.9 s, not 14.66 s), debug toggles at the top of the explainer.

Copy check (`saas-product-demo-video/scripts/check-copy.mjs`, captions plus cards and credits): revision 2 at 2.03 words/s over 127.6 s, 0 tells after replacing curly quotes (the "dog nose" caption and the Google quote) and an em dash in the credits.

## Attribution (end card)
Sample photos, Open Images V7, CC BY 2.0, modified (cropped, resized, overlaid by LiveScope); identified by matching the app's film strip against `ml/.cache/oi-causal`, metadata from `ml/runs/full.csv`:

| Subject | Image ID | Author | Original |
|-|-|-|-|
| dog | 716c8c4a707a478a | Fermented Thoughts | https://c3.staticflickr.com/5/4138/4944034504_6f250ea768_o.jpg |
| car | ea3ac8fd6e785008 | Autoviva | https://c1.staticflickr.com/6/5216/5536947549_88f45cb6fd_o.jpg |
| forks | d03b9c37cc6ceda1 | brett jordan | https://farm2.staticflickr.com/2571/13014315783_3b05674a7f_o.jpg |
| snail | ed9a50a23df2e446 | EO Waterbrunn | https://farm7.staticflickr.com/2060/2355067853_9436901cb9_o.jpg |

Plus: example crops in the app are Open Images photos (CC BY 2.0, cropped and resized; authors in the app's About and the README), Google's no-warranty sentence verbatim; DINOv2 ViT-S/14 with registers and its ImageNet linear head (Meta AI, Apache-2.0, converted to Core ML and split, modified); COCO 2017 (training activations only, no image redistributed); Qwen3-VL-8B-Instruct (Apache-2.0, offline labelling); ImageNet class names (Deng et al. 2009; WordNet, Princeton University); "App screens recorded in the iOS Simulator. All LiveScope code written during Arbiter Hacks V1, from 2026-11-28."

## What is in git
`asset/livescope-video/`: code, `BRIEF.md`, `src/data/numbers.json` (the pinned copy), `credits.ts`, tools. Not committed (`.gitignore`): `node_modules/`, `out/`, `public/footage/` (30 fps copies of the takes), `public/stills/`, `public/shots/`, `public/fonts/` (SF Mono, Apple font, copied locally from the system so headless Chrome can use it), any `.mp4`. Rebuild inputs with `tools/sync-inputs.sh`.

## Tests
- `npx tsc --noEmit`: pass.
- Stills of every scene and a 2 fps-equivalent sheet of the whole film: checked by eye (above).
- Render (revision 2): exit 0 in 2:05 wall time, 3,828/3,828 frames. Revision 1: exit 0 in 1:59 wall time (6 of 12 cores, nice 10); ffprobe confirms 1920x1080, 30/1, 124.8 s; a 1-per-6 s sheet of the rendered file (`/tmp/livescope-video/render-sheet.png`) and full-size frames decoded from it (`/tmp/livescope-video/stills-final/t*.png`) show every scene with its footage.
- Nobody has watched the film in motion; smoothness and pacing are not verified.

## Needs manual check
- Watch `/tmp/livescope-video/livescope-v1.mp4` once end to end (pacing, caption reading time).
- Real-device take (12/16-12/18) to replace the simulator clips; device fps/latency still unmeasured.

## Open issues
1. Resolved in revision 2: the first take ablated "dog nose" #1029 (boxer 0.31 → 0.36, Δ -0.03); livescope-app re-recorded the ablation with the Fine rail's "dog nose" #4432, and the cold open and causal shot now use it (top class +0.22, boxer 0.31 → 0.08, control boxer 0.31 → 0.32). The app picks control #470 where the Python gallery picks #486; both are matched controls (near-tie), values within 0.02 of the gallery (per the take's JSON).
2. Go live is no longer shown: the only Go-live take (`4GoLive.mp4`) ablates #1029, so mixing it with the #4432 take would show a different feature and numbers. A Go-live take on #4432 (ideally on the camera) can be added later to the causal scene.
3. No Mac footage: `/tmp/livescope-qa/mac/` holds stub snapshot-test renders (stub features, fake HUD numbers), so the outro is text only.
4. Silent film; music is the owner's pick.
5. `house-style` skill (named in the plan) is not installed in this environment; film-style, saas-product-demo-video and remotion-best-practices were used.
