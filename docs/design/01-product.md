# 01 Product: goals, flows, screens

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). Normative unless marked [verify] or "proposal".

## 1. One-sentence product

Point an iPhone at anything and watch, live and on-device, which interpretable features a vision transformer uses, patch by patch, from coarse concepts to fine ones, and see what happens to the model's own judgement when you remove one.

## 2. Goals

Rubric lines are the official Arbiter Hacks V1 criteria (https://arbiter-hacks-v1.devpost.com/): Technical Execution 35, Innovation & Originality 25, Completeness & Polish 25, Presentation & Demo Clarity 15 (ADR-021).

| ID | Goal | Rubric line it serves |
|-|-|-|
| G1 | A real sparse autoencoder (SAE), trained by us, runs inside the camera loop on an iPhone 16 Pro at >= 20 fps, with the backbone and SAE encoder fused into one Core ML model on the Neural Engine. | Technical Execution (35) |
| G2 | Every number shown in the app is computed on device from the current frame; nothing is precomputed per scene and nothing uses the network. | Technical Execution, Presentation honesty |
| G3 | Two things that, to our knowledge, no public SAE viewer does live on a phone [verify with a prior-art search in w4 before the writeup]: Matryoshka zoom (the same patch explained at 512, 2,048 and 8,192 features) and a causal check (ablate a feature, the downstream classifier's answer changes, a matched control ablation does not). | Innovation & Originality (25) |
| G4 | Every screen has designed loading, empty, error and permission-denied states; the app feels like a finished instrument, not a debug view. | Completeness & Polish (25) |
| G5 | Judges who cannot install the iPhone app can still see it work: a 2-3 min video, a macOS webcam build, a README gallery of real outputs, and a still-image CLI. | Presentation & Demo Clarity (15), Completeness |

## 3. Non-goals

- No server, account, analytics or network calls at runtime. The app never uploads frames.
- No on-device training, no on-device labelling, no text-to-feature search with a text encoder.
- No multiple backbones and no layer switching in the app (one backbone, one layer, one SAE).
- No feature steering or amplification; the causal demo only ablates (removes) features.
- No App Store or TestFlight release. Distribution to judges is the video, the unsigned Mac build, the README gallery and the CLI (see [08-demo-and-writeup.md](08-demo-and-writeup.md)).
- No Android, no iPad-specific layout (iPad runs the iPhone layout), no bespoke Mac layout (the Mac app shows the phone layout in a window, ADR-027).

## 4. Success criteria (measured, tied to the rubric)

Gates are pass/fail at the milestone named; others are targets checked in the verification matrix ([07-verification.md](07-verification.md)). "Reported" means measured and published, not gated.

| ID | Criterion | Threshold | When / where measured | Rubric |
|-|-|-|-|-|
| SC1 | Model latency (encoder + top-k) p50 on iPhone 16 Pro | <= 25 ms (target 12 ms; 5.5 ms on M4 Pro in spike A) | 12/2 with stub models (gates the start of R1), 12/5 with real models; HUD, manual check | Technical |
| SC2 | Full camera loop rate, live view, static scene | gate >= 20 fps; 15-20 fps runs the RISK-1 ladder in [10-risks.md](10-risks.md); floor 15 fps after the ladder | HUD, manual check | Technical |
| SC3 | Core ML fp16 vs PyTorch fp32 | patch cosine >= 0.99, top-10 overlap >= 80% | `ml` parity test | Technical |
| SC4 | SAE quality on held-out COCO tokens | explained variance >= 75% (full dictionary), dead < 10%, training <= 8 h on one RTX 5090 | R1, `metrics.json` | Technical |
| SC5 | Feature interpretability: 50 random features per trained layer (from features with >= 12 example images; the excluded count is reported), owner hand check of unlabelled crops | >= 60% meaningful | M1 (12/5), `ml/review/` CSV | Technical, Innovation |
| SC6 | VLM label accuracy, 50 random eligible features | >= 60% judged correct (honest number for the writeup) | M2 (12/10), `ml/review/` CSV | Polish |
| SC6b | Accuracy of labels the app actually shows (shown-label features across the uniform, frequency-weighted and demo samples) | >= 85% judged correct; calibrates the confidence threshold | M2, `review score` | Polish |
| SC7 | Raw model stability on a static scene | consecutive-frame top-5 Jaccard >= 0.6 (mean over 30 s) | HUD debug counter, manual check | Polish |
| SC8 | Stabilised feature rail on a static scene | rail changes <= 1 per 5 s | HUD debug counter, manual check | Polish |
| SC9 | Causal effect is specific | on 500 held-out images: ablating the feature with the largest activation x gradient attribution to the predicted class (ADR-047) drops the predicted class's probability more than a control matched on mass and spread in >= 80% of images, and the median drop exceeds the control's by >= 0.05 [verify after R1] | M1 (both layers), `causal.json` | Innovation, Technical |
| SC9b | Causal effect follows meaning | for features whose label is related to the predicted class, the drop exceeds a matched unrelated labelled feature's in >= 70% of images [verify after R2]; same numbers for the 30 demo features | M2, `causal.json` | Innovation |
| SC10 | Every screen state in section 7 has a reference snapshot in light and dark | 100%, enforced by a coverage test | snapshot tests | Polish |
| SC11 | App size | <= 150 MB installed | Xcode archive report | Polish |
| SC12 | Matryoshka zoom is visible | on 200 images: median share of covered patches whose dominant Map feature changes between Coarse and Fine >= 30%; median Fine-only coverage >= 10%; EV per level reported | M1 (both layers), `zoom.json`; owner eyeball of 5 photos at 3 levels | Innovation |
| SC13 | SAE preserves the model's behaviour | classifier top-1 agreement with SAE-reconstructed patch tokens, reported (target >= 85%) | R1, `metrics.json` | Technical |

## 5. Audience and language

Judges (international, technical) and curious people who know nothing about SAEs. The UI is English only (ADR-012). Terms are explained once in the About screen in plain words; the live UI uses "feature" and never "latent".

## 6. User flows

### F1 First launch to live view
1. Launch shows S0 Intro: one screen, product name, one sentence, a still image of the overlay on a real scene, button "Start microscope", quiet text button "Try sample photos". Model loading starts in the background at launch.
2. "Start microscope" requests camera permission (first time only). Granted: S1 Live view. Denied: S1 in state `cameraDenied`.
3. The intro is shown once; later launches open S1 directly. Settings (S6) can show it again. (S0 is a Tier B cut: if cut, first launch goes straight to S1 with a one-line explainer above the rail.)

### F2 Explore what the model sees
1. In S1, the feature rail at the bottom shows 5 stable features in the frame, each with label, a thumbnail and a live strength bar. At Mid and Fine, 3 of the 5 slots are reserved for the newest level's features (05 section 5.3), so a level change always changes the rail.
2. The overlay defaults to Map mode: each patch is tinted with the colour of whichever rail feature is strongest there; patches where no rail feature is active stay clear.
3. Tapping a rail chip switches to Spotlight mode for that feature: its exact per-patch heatmap; tapping the same chip again returns to Map.

### F3 Inspect a patch (tap inspector)
1. Tapping the image freezes the frame (live inference stops, the analysed frame stays on screen) and opens S2 Inspector as a sheet anchored to the tapped patch, which gets an outline.
2. S2 lists that patch's active features, strongest first, grouped by Matryoshka level, each with label ("Feature #id" while the catalog is interim; grey when low-confidence), activation bar and up to 2 example crops.
3. Tapping another patch while frozen updates S2 in place. Tapping a feature row opens S4 Feature detail. "Resume" (the sheet's only button) closes S2 and resumes live inference.

### F4 Matryoshka zoom
1. S1 has a 3-step level control: Coarse (512), Mid (2,048), Fine (8,192).
2. Changing level changes which features are eligible: Coarse uses only features 0-511, Mid 0-2,047, Fine all. The inspector stays cumulative and grouped; the rail reserves slots for the newest level (F2). The same patch therefore shows "animal" at Coarse and "dog ear fur" at Fine (example, not a promise).
3. A level change animates: the overlay cross-fades over 200 ms; rail chips that survive keep their place, new ones grow in within their own slot (scale 0.95 to 1, from the top edge, toward the level control; w2-app 2026-11-29).

### F5 Browse features (Tier B cut)
1. The browse button in S1's top bar opens S3 Feature browser as a sheet.
2. S3 shows labelled features, searchable by label text (substring, case-insensitive), filterable by level. A toggle "Show unlabelled" includes features whose label was hidden for low confidence; they show as "Feature #1234".
3. Tapping a row opens S4. S4 has "Find in camera": closes the browser and opens S1 in Spotlight mode for that feature, even if it is not in the rail; the heatmap is exact because it reads the feature's own activation column (04 section 2.3).
4. If S3 is cut, S4 stays reachable from the inspector and the rail (long-press a chip).

### F6 Causal demo
1. S4 and each S2 row have "Ablate". From S2 it opens S5 on the frozen frame: the readout is computed once on that still and does not move (ADR-024). A "Go live" control switches S5 to the live camera. From S4 (no frozen frame) S5 opens live.
2. S5 shows three rows: "Model sees" (original), "Without <feature>" (ablated) and, quieter, "Without a comparable feature" (matched control) or, when no feature qualifies, "Without a random direction" (the fallback control). The row is never empty. Each row shows the original's top 3 classes with probability bars, plus the change in the top class's probability.
3. In live mode the three rows stay pinned to the original's top 3 classes for at least 1 s before re-ranking, and probabilities are smoothed (250 ms time constant), so the panel is readable from a hand-held phone.
4. A hold-to-compare control (Tier A cut) flips the overlay between the feature's heatmap and the removed contribution.
5. Leaving S5 (back) returns to where it was opened from.

### F7 Sample photos
Available from S0, from `cameraDenied` and `cameraUnavailable` states, and from the S1 menu. Runs the same models on the bundled sample photos (the owner's own, 6-12; see [12-licensing.md](12-licensing.md)); all features work on the still, including inspector and causal view. This is also the simulator and snapshot-test path.

## 7. Screens and states

Screen IDs are design targets; every state is a state of its screen, not a separate screen.

### S0 Intro (Tier B cut)
- Content: wordmark, one sentence ("See the features a vision model uses, live, on your phone."), a still of the overlay on a real scene, primary "Start microscope", quiet "Try sample photos".
- States: `default`. No permission prompt is shown before the person presses "Start microscope".

### S1 Live view
Layout (iPhone portrait, visual v2, ADR-050): the capture screen is always dark. The analysed square image is full-bleed under the status bar, framed by hairline corner brackets, with a "16 × 16" mono label in its bottom-left corner. Chrome sits on dark glass panels over the image: top left the level tick scale (COARSE / MID / FINE with 512 / 2K / 8K in SF Mono and an amber centre index on the selected level), top right browse and settings in one panel. Directly under the image, a dark panel holds the feature rail as 5 compact readout strips (slot number, small crop thumbnail, label, SF Mono activation value, thin meter line in the feature colour; the selected strip is marked by the amber index, not a card), then the sample-photo film strip with hairline frames and mono numbers, and a circular shutter-style camera toggle. The HUD is off by default in Release; Debug shows one tiny SF Mono line in the image's bottom-right corner (fps, model ms, thermal), with the SC7/SC8 counters as a second line only when the debug setting is on. Outside the square the camera image continues, dimmed slightly so the analysed region is clear.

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
| `sampleMode` | sample photos chosen | the photo instead of camera, a strip of photo thumbnails, "Use camera" | swipe/select photo, Use camera |

### S2 Inspector (sheet over S1/S5, frozen frame)
- Rows: one per active feature at the tapped patch (from the top-k slots, filtered by current level), grouped by level with a small group header ("Coarse", "Mid", "Fine"). Each row: label (or "Feature #id"), confidence shown by text colour (primary text = shown label passed checks; grey = low-confidence label, only visible with "Show unlabelled", also stated in the VoiceOver hint; ~~filled/hollow dot~~ replaced 2026-11-29, ADR-050), activation bar normalised by the feature's `scale` (its 99th-percentile activation; values above it fill the bar), up to 2 example crops inline.
- Row actions: tap row opens S4; trailing "Ablate" opens S5 on this frozen frame.
- States: `default`, `empty` ("No feature is active on this patch at this level. Try Fine." when level < Fine, else "No feature is active on this patch."), `frozenSample` (same as default on a sample photo).

### S3 Feature browser (Tier B cut)
- Search field (filters as you type), level filter (All, Coarse, Mid, Fine), "Show unlabelled" toggle. Rows: thumbnail, label, level, how often it fires ("in 3% of patches").
- States: `default`, `noResults` ("No feature matches '<query>'." + "Clear search"), `catalogMissing` (same reason text as S1 `modelError`).

### S4 Feature detail
- Header: label, level, id, confidence in plain words ("Label checked on 16 held-out examples and 16 look-alikes: 94% right", from the attainable grid in [03-ml-pipeline.md](03-ml-pipeline.md) section 8.3). Example grid: up to 4 crops (up to 2 for unlabelled features; counts come from the catalog's `thumbTiers`). Stats: fires in N% of patches, typical strength. Actions: "Find in camera", "Ablate". Photo credits for all crops are listed in About (S6); `attributions.json` holds the per-crop mapping.
- States: `default`, `unlabelled` (label line reads "No reliable label yet" and the examples carry the explanation), `dense` (feature fires almost everywhere; note "Fires on most images; not shown in the live rail").

### S5 Causal view
- The frozen frame (opened from S2) or the live camera / a sample photo (opened from S4 or after "Go live"), with the exact Spotlight heatmap of the chosen feature; readout panel at the bottom with the three rows from F6; feature chip at top with a "Change" button that opens a picker of the current frame's top features; "Go live" / "Freeze" toggle.
- States: `frozen` (readout computed once on the still, numbers fixed), `live` (pinned rows, smoothed probabilities), `inactive` (feature not active in this frame: "This feature is not active here. Point the camera at something like the examples." with up to 4 crops), `computing` (first readout not yet ready, under 200 ms; rows show their labels with empty bars, no spinner), `tailError` (readout model failed: "The readout model could not run" + reason; heatmap keeps working).

### S6 Settings and About
- Settings: overlay strength (slider, 0.3-0.9, default 0.6), show HUD (toggle), show unlabelled features (toggle), show intro again. Debug builds only: stabilisation Off (one tuned preset otherwise, ADR-034).
- About: what LiveScope is in 4 short paragraphs (vision transformer, patches, sparse autoencoder, Matryoshka levels, causal check) with one diagram, model and data credits (DINOv2, COCO, Open Images with Google's no-warranty sentence, Qwen3-VL), the photo credits list from `attributions.json`, licences, build info (model contract version, sae id, app version).
- States: `default`.

## 8. Interaction details

- Tap targets >= 44 pt. Every non-root screen has a visible back or close control.
- Haptics: a light impact on freeze, nothing else.
- Motion: overlay cross-fade 200 ms on level or mode change; rail chip insert/remove 250 ms spring, from and to the chip's slot; sheet presentation is the system sheet. Reduce Motion replaces all of these with 150 ms opacity fades.
- Light and dark: the capture screens (S0, S1 with the S2 inspector panel, S5) are always dark, as on pro cameras; sheets (S3, S4, S6) follow the system. Chrome uses the design tokens (ADR-030, ADR-050): SF Pro for labels, SF Mono for every number, one warm amber accent, neutral greys, no purple. Filled amber is reserved for the one primary action per screen (near-black text on it in both appearances); amber text marks the selected value and deltas.
- Colour: the Map palette is 5 fixed, desaturated, colour-blind-checked hues assigned to rail slots (slot colour stays with the feature while it stays in the rail). Colour is never the only cue: the selected strip also has the amber index, and the inspector names features by label. Text contrast on panels and glass is at least 4.5:1 (worst measured 5.42:1, glass over a white photo).
- Instrument language across S2-S5: SF Mono small-caps section headers, a 16x16 dot mini-map of where a feature fires, before/after bars with mono numerals and the delta in amber (S5), "ABLATE" as a hairline-bordered mono capsule.
- Text: labels are short noun phrases, max 28 characters, truncated with an ellipsis; full label in S4.
- Dynamic Type (QA 2026-11-29): sheets (S3, S4, S6) support every size up to AX5; the capture screens (S0, S1 with the S2 panel, S5) cap at xxxLarge so the image, rail and controls stay on one screen, as on camera apps. Raising the cap would need a different rail layout.
- Accessibility: VoiceOver reads the rail as "Feature, <label>, strength <n> percent"; the image area has a hint "Double-tap to inspect the centre patch". The rotor patch cursor is a Tier A cut.

## 9. Mac webcam app (summary)

The same screens and states in the phone layout, inside a fixed-aspect window, with the webcam (mirrored for display) and sample photos (ADR-027). Built from w1-app onwards. Scope and differences are in [05-app-runtime.md](05-app-runtime.md) section 10.
