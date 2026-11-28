# 01 Product: goals, flows, screens

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Normative unless marked [verify] or "proposal".

## 1. One-sentence product

Point an iPhone at anything and watch, live and on-device, which interpretable features a vision transformer uses, patch by patch, from coarse concepts to fine ones, and see what happens to the model's own judgement when you remove one.

## 2. Goals

| ID | Goal | Rubric line it serves |
|-|-|-|
| G1 | A real sparse autoencoder (SAE), trained by us, runs inside the camera loop on an iPhone 16 Pro at >= 20 fps, with the backbone and SAE encoder fused into one Core ML model on the Neural Engine. | Technical execution (35) |
| G2 | Every number shown in the app is computed on device from the current frame; nothing is precomputed per scene and nothing uses the network. | Technical execution, demo honesty |
| G3 | Two things no public SAE viewer does live: Matryoshka zoom (the same patch explained at 512, 2048 and 8192 features) and a causal check (ablate a feature, the downstream classifier's answer changes, a matched random ablation does not). | Originality (25) |
| G4 | Every screen has designed loading, empty, error and permission-denied states; the app feels like a finished instrument, not a debug view. | Completeness and polish (25) |
| G5 | Judges who cannot install the iPhone app can still see it work: a 2-3 min video, a macOS webcam build, and a README with measured numbers and a still-image CLI. | Demo (15), completeness |

## 3. Non-goals

- No server, account, analytics or network calls at runtime. The app never uploads frames.
- No on-device training, no on-device labeling, no text-to-feature search with a text encoder (cut; see [09-schedule.md](09-schedule.md) cut order).
- No multiple backbones and no layer switching in the app (one backbone, one layer, one SAE).
- No feature steering or amplification; the causal demo only ablates (removes) features.
- No App Store release. Distribution to judges is the video, the Mac build and the README (see [08-demo-and-writeup.md](08-demo-and-writeup.md)).
- No Android, no iPad-specific layout (iPad runs the iPhone layout).

## 4. Success criteria (measured, tied to the rubric)

Week-1 gates are pass/fail; later criteria are targets checked in the verification matrix ([07-verification.md](07-verification.md)).

| ID | Criterion | Threshold | Where measured | Rubric |
|-|-|-|-|-|
| SC1 | Model latency (encoder + top-k) p50 on iPhone 16 Pro | <= 25 ms (target 12 ms; 5.5 ms on M4 Pro in spike A) | in-app HUD, manual check | Technical |
| SC2 | Full camera loop rate, live view, static scene | >= 20 fps; fallback below 15 fps | in-app HUD, manual check | Technical |
| SC3 | Core ML fp16 vs PyTorch fp32 | patch cosine >= 0.99, top-10 overlap >= 80% | `ml` parity test | Technical |
| SC4 | SAE quality on held-out tokens | explained variance >= 75% (full dictionary), dead < 10%, training <= 8 h on one RTX 5090 | `metrics.json` | Technical |
| SC5 | Feature interpretability, 50 random features, owner hand check | >= 60% meaningful | `ml/review/` CSV | Technical, originality |
| SC6 | VLM label accuracy on the same 50 | >= 60% judged correct | `ml/review/` CSV | Polish |
| SC7 | Raw model stability on a static scene | consecutive-frame top-5 Jaccard >= 0.6 | on-device log, manual check | Polish |
| SC8 | Stabilized feature rail on a static scene | rail changes <= 1 per 5 s | on-device log, manual check | Polish |
| SC9 | Causal effect is specific | on 500 held-out images, ablating the top feature on the predicted class drops its logit more than a matched random ablation in >= 80% of images [verify: first offline eval in w2-ml] | `ml` causal eval | Originality, technical |
| SC10 | Every screen state in section 7 has a snapshot in light and dark | 100% | snapshot tests | Polish |
| SC11 | App size | <= 150 MB installed | Xcode archive report | Polish |

## 5. Audience and language

Judges (international, technical) and curious people who know nothing about SAEs. The UI is English only (ADR-012). Terms are explained once in the About screen in plain words; the live UI uses "feature" and never "latent".

## 6. User flows

### F1 First launch to live view
1. Launch shows S0 Intro: one screen, product name, one sentence, a looping 3 s preview still of the overlay, button "Start microscope", quiet text button "Try sample photos".
2. "Start microscope" requests camera permission (first time only). Granted: S1 Live view. Denied: S1 in state `cameraDenied`.
3. The intro is shown once; later launches open S1 directly. About (S6) can show it again.

### F2 Explore what the model sees
1. In S1, the feature rail at the bottom shows the 5 strongest stable features in the frame, each with label, a thumbnail and a live strength bar.
2. The overlay defaults to Map mode: each patch is tinted with the colour of whichever rail feature is strongest there; patches where no rail feature is active stay clear.
3. Tapping a rail chip switches to Spotlight mode for that feature: a single-feature heatmap; tapping the same chip again returns to Map.

### F3 Inspect a patch (tap inspector)
1. Tapping the image freezes the frame (live inference stops, the analysed frame stays on screen) and opens S2 Inspector as a sheet anchored to the tapped patch, which gets an outline.
2. S2 lists that patch's active features, strongest first, grouped by Matryoshka level, each with label, confidence marker, activation bar and 4 example crops.
3. Tapping another patch while frozen updates S2 in place. Tapping a feature row opens S4 Feature detail. "Resume" (the sheet's only button) closes S2 and resumes live inference.

### F4 Matryoshka zoom
1. S1 has a 3-step level control: Coarse (512), Mid (2,048), Fine (8,192).
2. Changing level changes which features are eligible for the rail, the Map overlay and the inspector: Coarse uses only features 0-511, Mid 0-2047, Fine all. The same patch therefore shows "animal" at Coarse and "dog ear fur" at Fine (example, not a promise).
3. A level change animates: the overlay cross-fades over 200 ms; rail chips that survive keep their place, new ones grow in from the level control.

### F5 Browse features
1. The browse button in S1's top bar opens S3 Feature browser (a sheet on iPhone, a sidebar section on Mac).
2. S3 shows labelled features, searchable by label text (substring, case-insensitive), filterable by level. A toggle "Show unlabelled" includes features whose label was hidden for low confidence; they show as "Feature #1234".
3. Tapping a row opens S4. S4 has "Find in camera": closes the browser and opens S1 in Spotlight mode for that feature, even if it is not in the rail.

### F6 Causal demo
1. S4 and each S2 row have "Ablate". It opens S5 Causal view on the live camera with that feature selected.
2. S5 shows the classifier readout twice: "Model sees" (original) and "Without <feature>" (ablated), each the top 3 ImageNet classes with probability bars, plus the change in the top class's probability. A third, quieter row shows "Without a random feature" (matched control).
3. A hold-to-compare control lets the person flip the overlay between the feature's heatmap and the removed contribution.
4. Leaving S5 (back) returns to where it was opened from.

### F7 Sample photos
Available from S0, from `cameraDenied` and `cameraUnavailable` states, and from the S1 menu. Runs the same model on 12 bundled photos (licensed, see [12-licensing.md](12-licensing.md)); all features work on the still, including inspector and causal view. This is also the simulator and snapshot-test path.

## 7. Screens and states

Screen IDs are design targets; every state is a state of its screen, not a separate screen.

### S0 Intro
- Content: wordmark, one sentence ("See the features a vision model uses, live, on your phone."), still preview of the overlay, primary "Start microscope", quiet "Try sample photos".
- States: `default`. No permission prompt is shown before the person presses "Start microscope".

### S1 Live view
Layout (iPhone portrait): the analysed square camera frame fills the width, centred vertically in the safe area; top bar row: level control (left), browse button and menu (right) in one capsule; bottom: feature rail (5 chips, horizontally laid out, scroll only on overflow). The HUD (fps, model p50/p95 ms, thermal state) is a small text line under the top bar, shown only when enabled in Settings (on by default in debug builds, off in release). Outside the square the camera image continues, dimmed slightly so the analysed region is clear.

| State | Trigger | Shows | Next action offered |
|-|-|-|-|
| `loadingModel` | models or catalog still compiling/loading (the first launch compiles for the Neural Engine, 10-15 s on a Mac in spike A) | camera preview without overlay, a line "Preparing the model for this phone..." with a step count ("1 of 2: vision model", "2 of 2: feature catalog") and, on first launch, "This happens once." [verify caching on device] | none (wait) |
| `live` | normal | overlay, rail, HUD | tap image, rail chips, level, browse |
| `frozen` | tap on image | analysed frame held, patch outline, S2 open | Resume |
| `noFeatures` | rail empty for > 1 s (e.g. lens covered, very dark) | line "Nothing stands out here. Point the camera at objects or textures." | none |
| `cameraDenied` | permission denied or restricted | explanation, "Open Settings", "Try sample photos" | both buttons |
| `cameraUnavailable` | no camera (simulator), camera in use by another app, or session interrupted | "The camera is not available right now." plus reason when known, "Try sample photos" | button; auto-recovers when the interruption ends |
| `thermalReduced` | `ProcessInfo.thermalState == .serious` | HUD-independent small line "Running slower to keep the phone cool" | none |
| `thermalPaused` | `.critical` | inference paused, line "Paused while the phone cools down" | auto-resume at `.fair` or better |
| `modelError` | model failed to load, or model/catalog contract mismatch | "The model could not be loaded" + the exact reason (e.g. "catalog sae id 3f2a... does not match model 9c1b..."), "Try again" | Try again |
| `sampleMode` | sample photos chosen | the photo instead of camera, a strip of 12 photo thumbnails, "Use camera" | swipe/select photo, Use camera |

### S2 Inspector (sheet over S1/S5, frozen frame)
- Rows: one per active feature at the tapped patch (from the model's top-k slots, filtered by current level), grouped by level with a small group header ("Coarse", "Mid", "Fine"). Each row: label (or "Feature #id"), confidence marker (filled dot = shown label passed checks; hollow = low-confidence label, only visible with "Show unlabelled"), activation bar normalised to that feature's dataset max, 4 example crops.
- Row actions: tap row opens S4; trailing "Ablate" opens S5.
- States: `default`, `empty` ("No feature is active on this patch at this level. Try Fine." when level < Fine, else "No feature is active on this patch."), `frozenSample` (same as default on a sample photo).

### S3 Feature browser
- Search field (filters as you type), level filter (All, Coarse, Mid, Fine), "Show unlabelled" toggle. Rows: thumbnail, label, level, how often it fires ("in 3% of patches").
- States: `default`, `noResults` ("No feature matches '<query>'." + "Clear search"), `catalogMissing` (same reason text as S1 `modelError`).

### S4 Feature detail
- Header: label, level, id, confidence ("Label checked against 12 held-out examples: 0.91", plain words, see [03-ml-pipeline.md](03-ml-pipeline.md) section 8). Example grid: up to 12 crops with attribution on long-press (photo credit and licence). Stats: fires in N% of patches, typical strength. Actions: "Find in camera", "Ablate".
- States: `default`, `unlabelled` (label line reads "No reliable label yet" and the examples carry the explanation), `dense` (feature fires almost everywhere; note "Fires on most images; not shown in the live rail").

### S5 Causal view
- Live camera (or sample photo) with Spotlight heatmap of the chosen feature; readout panel at bottom with the three rows from F6; hold-to-compare control; feature chip at top with a "Change" button that opens a picker of the current frame's top features.
- States: `default`, `inactive` (feature not active in this frame: "This feature is not active here. Point the camera at something like the examples." with 4 crops), `computing` (first readout not yet ready, under 200 ms; rows show their labels with empty bars, no spinner), `tailError` (readout model failed: "The readout model could not run" + reason; heatmap keeps working).

### S6 Settings and About
- Settings: overlay strength (slider, 0.3-0.9, default 0.6), show HUD (toggle), stabilisation (Off / Normal / Strong, default Normal; maps to EMA presets in [05-app-runtime.md](05-app-runtime.md)), show unlabelled features (toggle), show intro again, "Export debug log" (debug builds only: per-frame raw top-5 and rail as JSON lines, shared via the share sheet, used for SC7/SC8).
- About: what LiveScope is in 4 short paragraphs (vision transformer, patches, sparse autoencoder, Matryoshka levels, causal check) with one diagram, model and data credits, licences list, build info (model contract version, sae id, app version).
- States: `default`.

## 8. Interaction details

- Tap targets >= 44 pt. Every non-root screen has a visible back or close control.
- Haptics: a light impact on freeze, nothing else.
- Motion: overlay cross-fade 200 ms on level or mode change; rail chip insert/remove 250 ms spring, from and to the chip's slot; sheet presentation is the system sheet. Reduce Motion replaces all of these with 150 ms opacity fades.
- Light and dark: follow the system. The camera area is identical in both; chrome uses system materials.
- Colour: the Map palette is 5 fixed, colour-blind-checked hues assigned to rail slots (slot colour stays with the feature while it stays in the rail). Colour is never the only cue: the selected chip also has a border, and the inspector names features by label.
- Text: labels are short noun phrases, max 28 characters, truncated with an ellipsis; full label in S4.
- Accessibility: VoiceOver reads the rail as "Feature, <label>, strength <n> percent"; the image area has a hint "Double-tap to inspect the centre patch; use the rotor to move between patches" (rotor moves a patch cursor).

## 9. Mac webcam app (summary)

Same screens and states, laid out for a window: image area left, a right sidebar that holds the rail (vertical), inspector and browser as sections; Settings in the standard Settings window. Scope and differences are in [05-app-runtime.md](05-app-runtime.md) section 10.
