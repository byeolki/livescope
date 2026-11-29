# LiveScope demo video v1: brief

## Inputs
- Footage: headless iOS Simulator recordings by livescope-app (`/tmp/livescope-qa/video/`), copied into
  `public/footage/` by `tools/sync-inputs.sh`; screenshots from `/tmp/livescope-shots-v2/` and `/tmp/livescope-qa/`.
  None of it is committed.
- Numbers: `src/data/numbers.json`, a copy of `ml/results/numbers.json` (ml worktree, sha256 in the report).
  `src/data/numbers.ts` reads it; code only rounds. On-screen numbers inside app captures are the app's own output.
- Photo credits: `src/data/credits.ts` (Open Images metadata from `ml/runs/full.csv`).
- No soundtrack and no voice-over: captions only (conductor brief). The film is not beat-cut; scene and event
  frames come from the footage's own events.

## Look (and why)
White stage from the owner's accepted film style (`film-style`), with the app's own always-dark ADR-050 instrument
screens floating on it. The two do not conflict: film-style says colour comes only from what is inside the real
screens, and here that is the dark capture screen with its single amber accent. A dark stage would merge with the
dark screens and lose the screen edge; it was also among the owner's rejected rounds of the Dadeum film. No phone
frame (real screens, not a device), two neutral shadows, flat camera with heavy-head easing, captions in
near-black SF Pro 600, numbers in SF Mono (ADR-050).

## The argument
Remove one feature and the model's own answer shifts; remove a comparable one and nothing happens. The cold
open shows it, the middle shows where the features come from, the causal scene shows it in full with the control.

## Script (see `src/timing.ts` for frames)
1. Cold open, ablation frozen on the dog, "dog nose" at Fine: the readout shifts away from "boxer"; the control row
   stays. Then the wordmark.
2. Live map at three levels (sample mode).
3. Tap a patch: the inspector.
4. Zoom: the same patch, Coarse to Fine.
5. Causal view in full with the control, then Go live.
6. Numbers card (from numbers.json).
7. Feature browser, detail, Find in camera.
8. Outro: wordmark and repository.
9. Credits: sample photos (CC BY 2.0, modified) and models/data.

## Assumptions (vetoable)
- English captions (Devpost judges).
- 30 fps master; simulator recordings are resampled to 30 fps by Remotion.
- The Debug HUD line in the captures shows simulator timings; the film never claims phone fps or ms.
- Numbers card shows layer 11 (ADR-048) only.
