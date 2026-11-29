# LiveScope demo video v1: report

- Status: **done**. v1 rendered for the early Devpost submission; not uploaded anywhere. A real-device take can replace the simulator footage later (same scene specs, new clips).
- Worker: `livescope-video` on `work/video` (from main 13d2a02). Commits: 42f5c9d, c36930b, 6d67dba, 2a0025f, plus this report.
- Plan: [livescope-w2-video.md](livescope-w2-video.md) (structure from [08-demo-and-writeup.md](../design/08-demo-and-writeup.md) section 1), conductor brief of 2026-11-29.

## Output
- Render: `/tmp/livescope-video/livescope-v1.mp4`, 1920x1080, 30 fps, H.264 (CRF 16, yuv420p), no audio track, 124.8 s (2:04.8), 53,433,170 bytes (53.4 MB), about 3.4 Mbit/s.
- Command: `cd asset/livescope-video && nice -n 10 npx remotion render Film /tmp/livescope-video/livescope-v1.mp4 --concurrency=6 --codec=h264 --crf=16` (6 of 12 cores). No Studio, no browser or player window was opened.
- Silent: no voice-over and no music. Captions only (conductor brief); the owner picks a song later if wanted (film-style rule 21), so the film is not beat-cut.

## Look, and why
White stage from the owner's accepted film style, with the app's always-dark ADR-050 instrument screens floating on it, no device frame, two neutral shadows, flat camera with heavy-head easing, near-black SF Pro captions, SF Mono numbers. Film-style says colour comes only from what is inside the real screens; here that is the dark capture screen with its single amber accent, so the two rules agree. A dark stage would merge with the dark screens and lose the screen edge (and dark stages were among the rounds the owner rejected for the Dadeum film). Brief: `asset/livescope-video/BRIEF.md`.

## Structure and timings (30 fps, 3,744 frames, 2:04.8)

| # | Scene | Time | Source | Captions |
|-|-|-|-|-|
| 1 | Cold open: ablation on the frozen dog, "dog nose" at Fine | 0:00-0:20 | `3AblationFrozen.mp4` 10.6 s on (inspector -> S5 at 11.75 s), then a still of the same take at 14.0 s | "Remove one feature." / "Without "dog nose", the answer shifts." / "Without a comparable feature, nothing moves." |
| 2 | Title | 0:20-0:24 | - | LiveScope / "The features a vision model uses, patch by patch." |
| 3 | How it works (the one explanatory shot) | 0:24-0:36 | `6Settings.mp4` 8.0 s on (S6 opens 8.96 s), then a still at 11.0 s; camera on the app's About diagram | "How it works." / "DINOv2 reads every patch. Our sparse autoencoder finds the features in it." |
| 4 | Live map at three levels, then car and forks | 0:36-0:57.8 | `1SampleModeLevels.mp4` 10.4-25.4 s and 25.4-32.2 s; level changes at 11.39 / 13.79 / 16.14 / 18.55 / 20.93 / 23.32 s, car 25.57 s, forks 28.91 s | "Every patch." / "Coarse." / "Mid." / "Fine." / "Switch levels any time." / "Any photo, any patch." |
| 5 | Tap inspector and zoom (same patch, Coarse to Fine) | 0:57.8-1:10.8 | `2Inspector.mp4` 8.2-17.0 s (opens 9.15 s, scrolls to Mid/Fine 13.07-16.14 s), then a still at 16.6 s | "Tap a patch." / "See what fires there." / "Same patch, Coarse to Fine." |
| 6 | Causal view in full with the control, Go live | 1:10.8-1:23.8 | `4GoLive.mp4` 5.0-18.0 s (S5 5.67 s, live 10.0-14.36 s, frozen again) | "One feature, subtracted exactly." / "Go live: every frame." / "Control: same size, same spread." |
| 7 | Numbers card | 1:23.8-1:30.8 | `src/data/numbers.json` | four figures, below |
| 8 | Browser, detail, Find in camera | 1:30.8-1:45.8 | `5BrowserDetailFind.mp4` 8.6-21.0 s (browser 9.21, search 11.08, detail 16.9-17.2, Find 20.6 s), then a still at 21.0 s | "Browse every labelled feature." / "Each label checked on held-out examples." / "Find it in the camera." |
| 9 | Outro | 1:45.8-1:52.8 | - | LiveScope / github.com/byeolki/livescope / "Code, numbers and gallery" |
| 10 | Credits | 1:52.8-2:04.8 | `src/data/credits.ts` | photo credits, models and data |

Every app scene carries a small "Recorded in the iOS Simulator" line. Scene table: `node tools/scene-table.mjs`. Footage events were measured from the recordings' frame timestamps (ffprobe) and checked on frames.

## Sources of every number
- On the numbers card, all read by `src/data/numbers.ts` from `src/data/numbers.json`, a copy of `ml/results/numbers.json` at ml commit 217b4ea (sha256 `d0c7439d…242321073`, identical to the ml worktree file when rendered); layer 11 (`4addb00fe6ff`, ADR-048); code only rounds:
  - 98.6%: `sc9_attribution_rule.share_feature_beats_control` (0.986), "of 500 images" from `.images`; source `artifacts/4addb00fe6ff/causal.json`.
  - 0.835: `sc4.ev_coco_heldout[2]` (Fine, COCO held-out).
  - 1,244: `labelling.shown_in_catalog`, threshold `catalog_threshold` 0.75.
  - $2.13 and "32 min": `project.gpu_rental_total_cost_usd` (2.126) and `sc4.train_seconds_both_layers` (1901 s).
  - Footnote on the card: "iPhone latency and fps are not measured yet." No phone fps or ms anywhere; no Mac latency shown either.
- Inside the app captures: the app's own output on the simulator (readout probabilities, Δ, labels, label check "84% right", "8,192" in the About diagram). None is typed in editing.
- Hand-typed in captions: none. No caption contains a number.

## Stills checked
Full 1080p stills of every scene were rendered with `npx remotion still`-equivalent `node tools/stills.mjs` (one bundle, headless, `--no-open` not needed: the Node API opens nothing) and read at full size:
- `/tmp/livescope-video/stills1/`, `/tmp/livescope-video/stills2/`, `/tmp/livescope-video/stills3/` (rounds 1-3), `/tmp/livescope-video/stills-final/` (frames decoded from the final MP4)
- Full-film pass every 1.5 s: `/tmp/livescope-video/pass/` with sheets `/tmp/livescope-video/pass-a.png`, `pass-b.png`.
Fixes made from the stills: captions that crowded or overlapped the phone during pushes (cold open, explainer, levels, inspector), the readout push that touched the frame edge, browser caption timings (the detail opens at 16.9 s, not 14.66 s), debug toggles at the top of the explainer.

Copy check (`saas-product-demo-video/scripts/check-copy.mjs`, captions plus cards and credits): 258 words over 124.5 s, 2.07 words/s, 0 tells after replacing curly quotes (the "dog nose" caption and the Google quote) and an em dash in the credits.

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
- Render: exit 0 in 1:59 wall time (6 of 12 cores, nice 10); ffprobe confirms 1920x1080, 30/1, 124.8 s; a 1-per-6 s sheet of the rendered file (`/tmp/livescope-video/render-sheet.png`) and full-size frames decoded from it (`/tmp/livescope-video/stills-final/t*.png`) show every scene with its footage.
- Nobody has watched the film in motion; smoothness and pacing are not verified.

## Needs manual check
- Watch `/tmp/livescope-video/livescope-v1.mp4` once end to end (pacing, caption reading time).
- Real-device take (12/16-12/18) to replace the simulator clips; device fps/latency still unmeasured.

## Open issues
1. **The cold-open effect is small in this take.** The app's "dog nose" here is #1029 (control #327): American Staffordshire terrier 0.59 -> 0.56, boxer 0.31 -> **0.36** (Δ -0.03); control Δ +0.00. The conductor's suggested caption ("stops thinking boxer", boxer 0.30 -> 0.09) describes the gallery's feature #4432, which is not what the take shows, so the film says only "the answer shifts" and "nothing moves" for the control. For a stronger cold open, re-record the ablation with #4432 (via "Change" in S5) or another demo feature from w3-ml's candidates.
2. Go live runs on a sample photo, so the live readout looks the same as the frozen one; a camera take shows it better.
3. No Mac footage: `/tmp/livescope-qa/mac/` holds stub snapshot-test renders (stub features, fake HUD numbers), so the outro is text only.
4. Silent film; music is the owner's pick.
5. `house-style` skill (named in the plan) is not installed in this environment; film-style, saas-product-demo-video and remotion-best-practices were used.
