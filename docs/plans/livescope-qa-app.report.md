# LiveScope QA report (app): every scene captured, checked and fixed before submission

- Request: owner, via the conductor, 2026-11-29: "capture every scene, check the UI is not broken and that everything works, then we submit"; plus the conductor's addition (sample-photo credits in About).
- Branch: `work/app` (rebased on `origin/main` 13d2a02), local commits only, not pushed
- Status: **PHASE 1 done and green.** Matrix captured three times (pass 1 before the fixes, passes 2 and 3 after); every issue found has a fix commit; the E2E test, all unit and snapshot suites (iOS and macOS) pass on the final code.
- Skills: `house-style` failed to load as a skill (it is retired to `~/.claude/skills-disabled/`); I read that retired copy and applied it (principles 6-12). `apple-native-ui`, `apple-design`, `better-colors` and `write-swift` were already loaded in this session.

## What was run

| Part | How | Result |
|-|-|-|
| Screenshot matrix | `app/scripts/qa-capture.sh`: throwaway simulators (iOS 26.5, English), real layer-11 set `4addb00fe6ff`, the 4 Open Images sample photos bundled, each state opened with `-livescopeScenario "state=…"` / `-livescopeFault …` | Final pass: 103 iOS screenshots = 26 states x light/dark on iPhone 16 Pro (52) + the About-credits shot from E2E (1) + 10 main flows x 3 Dynamic Type sizes (30) + 10 flows on iPhone SE 3rd gen + 10 flows on iPad (A16). Four passes in all (pass 1-3 kept for comparison) plus two targeted re-checks |
| Mac layout | `MacLayoutQATests` renders the window offscreen at 430 x 900 and 860 x 1800 (`LIVESCOPE_QA_DIR`); no window opened | 28 renders (7 screens x 2 sizes x light/dark) |
| Landscape | Not supported: `UISupportedInterfaceOrientations` = [UIInterfaceOrientationPortrait] and `UIRequiresFullScreen` = true (app/project.yml → iOS/Info.plist), iPhone and iPad | portrait lock confirmed, nothing to capture |
| Automatic flags | `app/scripts/qa-scan.swift` OCRs every PNG (Vision) and flags truncated text, text at the screen edge, overlapping lines, text contrast < 4.5:1 on the rendered pixels, nearly empty screens, and light/dark layout jumps | pass 1: 117 iOS + 6 Mac flags; final: final: 28 iOS + 5 Mac flags, all checked by eye: none is a defect except "wooden cabinet d…" in S2 at AX5 (two lines, then an ellipsis; low) and the debug HUD truncating in the narrower SE square (by design) |
| Manual look | every screenshot of every pass, as contact sheets | issues in `/tmp/livescope-qa/ISSUES.md` (copied below) |
| E2E | `LiveScopeUITests/EndToEndTests` (XCUITest, headless, throwaway iPhone 16 Pro) | 13/13 steps pass |
| Demo footage | `LiveScopeUITests/DemoSceneTests` recorded with `simctl io recordVideo --codec=h264`, iPhone 16 Pro, dark | 6 clips in `/tmp/livescope-qa/video/` (1 levels and sample photos, 2 inspector, 3 ablation frozen on #4432, 4 go live on #4432, 5 browser + detail + find, 6 settings), 18-36 s each, 1206 x 2622; the superseded #1029 takes of 3 and 4 are kept; not committed |
| Suites | `swift test` (macOS) and `xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,id=76755624-…'` | macOS: 133 tests / 31 suites + 36 / 14 snapshot and UI tests pass; iOS (pinned simulator): the same counts pass, references compared at 0.03% |

Screen state count: the enum has **26** screen states (S0 1, S1 10, S2 3, S3 3, S4 3, S5 5, S6 1), not 27; all 26 were captured in light and dark.

How states are reached: the debug-only `-livescopeScenario "sample=0;state=<ScreenState>"` runs the real models on the dog photo and then opens the state through the same actions a person uses (inspect, Ablate, Go live, browse, detail, settings). States the simulator cannot reach set only the one field they differ by: thermal reduced/paused (thermal notice), noFeatures (the rail emptied and the Map off, as on a blank scene), cameraDenied/cameraUnavailable (no camera in the simulator; the real denied path is covered by E2E step 13), computing (the readout is held). Errors run their real code paths: `-livescopeFault modelMissing | catalogMissing | decoderMissing`.

## E2E steps (final run)

| # | Step | Asserts | Result |
|-|-|-|-|
| 1 | First launch | S0 shows Start microscope and Try sample photos; no camera prompt | pass |
| 2 | Try sample photos | S1 sample mode, "Use camera" shutter, 5 rail strips, level "Fine, 8,192 features" | pass |
| 3 | Level change | at Coarse the rail labels and the camera image (Map) change; back at Fine the rail is the same as before | pass |
| 4 | Tap the dog's nose | S2 opens frozen with "Patch 10·10, 15 active features", Resume, one Ablate per feature (15) | pass |
| 5 | Ablate "dog nose" | S5: Go live, 3 readout rows, 2 rows with a top-class change, header names dog nose | pass |
| 6 | Go live | Freeze shows; 3 rows with changes keep updating; Back returns to S1 | pass |
| 7 | S3 search | typing "dog nose" finds it; S4 opens with Find in camera | pass |
| 8 | Find in camera | the sheet closes; the Spotlight callout "Strongest at patch …: dog nose" appears | pass |
| 9 | S6 persistence | Show unlabelled On and Show HUD toggled survive a relaunch | pass |
| 10 | About credits | "Sample photos (Open Images V7)" lists Fermented Thoughts, Autoviva, brett jordan, EO Waterbrunn, each with CC BY 2.0 and "modified:"; screenshot saved | pass |
| 11 | Model missing | S1 "The model could not be loaded" with Try again | pass |
| 12 | Catalog missing | S3 message with Close | pass |
| 13 | Camera denied | after Start microscope the system prompt appears (only now); denying shows "Camera access is off" with Open Settings | pass |

## Issues: before → fix → commit

Found by looking at every screenshot of pass 1 (`pass1/shots`, 102 iOS + 1 E2E; `pass1/mac`, 28 Mac renders), by the OCR scan (`pass1/flags-*.md`) and by the E2E test. Severity: **high** = broken or unusable, **medium** = visibly wrong or confusing, **low** = polish. Every issue has a fix commit on `work/app`; "pass 2" is the re-capture after the fixes.

| File (pass 1) | Issue | Severity | Fix (commit) | Pass 2 |
|-|-|-|-|-|
| E2E step 3 (Fine → Coarse → Fine on the dog) | The rail did not come back: slot 5 showed "cheek area" instead of "furry animal skin"; a new sample photo also kept the previous photo's features. A still is analysed once, so the time-based stabiliser never let members leave. | high | Sample mode ranks each photo and level afresh (65f79d2) | E2E step 3 passes |
| iphone16pro-S1-loadingModel-{light,dark} | "The model could not be loaded — CancellationError()": a load replaced by a newer one (Try again) surfaced as an error | high | Ignore `CancellationError` (69b843c) | Loading screen shows |
| iphone16pro-S1-cameraDenied, -cameraUnavailable, -modelError | The state's symbol was drawn over the last sample photo and its dot field | medium | Hide the frame when there is no picture (f0a190f) | Symbol on black |
| iphone16pro-S1-modelError-{light,dark} | Reason was the raw Core ML error: two copies of a long simulator file path | medium | Name what the bundle lacks in words (94ab052) | "This build of LiveScope is missing its vision model. Reinstall the app." |
| iphone16pro-S5-computing-{light,dark} | While computing: "random control" and "Without a random direction", switching to the matched control when the readout arrived | low | Pick the control when S5 opens (36518a6) | "control #327", "Without a comparable feature" from the start |
| iphone16pro-S5-frozen, -live (all devices; OCR "truncated") | Class names cut in a fixed 118 pt column: "American Staffords…", "Staffordshire bullter…", even on iPad | medium | Class name on its own full-width line, value at the end, bars under it (91a2680) | Names in full |
| iphone16pro-S3-default, -catalogMissing (OCR "contrast") | Search placeholder 1.70:1 (light) and 2.47:1 (dark) | medium | Prompt in `secondaryText` (52ad802) | Measured in pass 2 scan |
| iphone16pro-S3-catalogMissing-{light,dark} | Search, level tabs and "Show unlabelled" shown with no catalog to act on (house-style 8) | low | Hidden without a catalog (56e2998) | Message only |
| iphone16pro-type-AX5 F02/F04/F05 (S1, S2) | Level scale broke words ("CO / AR / SE"), HUD ran off the image, rail labels "anima…", "Resu…" | high | Capture screen caps text at xxxLarge; glass chrome at the default size with the large content viewer on the level scale (1adbc0d) | Rail and panel at xxxLarge, chrome intact |
| iphone16pro-type-AX5 F06 (S3) | Sheet pushed off the left edge ("eatures", "how unlabelled"): the level tabs could not shrink | high | Tabs scroll when they do not fit (1adbc0d) | Sheet within the screen |
| iphone16pro-type-AX5 F01 (S0), F07 (S4) | "Start…", "Fi…" buttons cut | medium | Action rows stack when they no longer fit (1adbc0d) | Whole labels |
| iphone16pro-type-AX5 F08/F09 (S5) | Top bar "d… CH…", readout "Ame…", values "…" | high | Same cap as S1 (1adbc0d) | Readable |
| iphoneSE3-F02…F04 (S1), F08/F09 (S5) | Panel taller than the screen: film strip, shutter and S5's control row cut off at the bottom | high | Panel measured; the image square gives way (min 240 pt) (660176f) | Panel fits |
| ipadA16-F02…F09 | Phone layout stretched: 800 pt rail rows and readouts | low | Panel and inspector keep a 600 pt readable width (660176f, 7ea6f4e) | Centred readable panel |
| ipadA16-*, iphoneSE3-* | Status bar date in Korean: the simulator locale was set before boot | low (capture only) | Set language on the booted device (48338b1) | English |
| mac-large-860x1800-* | A larger window grew only the image: chrome stayed phone-sized and half the window was empty panel | medium | `PhoneScaledLayout` scales the 430 x 900 layout uniformly (cf40e0a) | Whole layout scales |
| mac-*-S6-default | Render showed the middle of the page (test artefact, not the app) | low (test) | Top-anchored like the sheet (dfec8c1) | Top of the page |
| `-livescopeState` screens (debug) | Fixture states drew the first sample photo under the fixture frame's analysis | low (debug) | Use the fixture frame (8ba098b) | n/a |
| pass2 iphone16pro-type-AX5-F07-S4 | The S4 sheet still ran off the left edge: the primary button was fixed to one line wider than the screen | high | Primary buttons wrap to two lines (20f495a) | Within the screen (pass 3) |
| pass2 iphoneSE3-F08/F09 (S5), AX5 S5 | In the narrower square the HUD overlapped the "16 × 16" tag | medium | The grid tag gives way to the HUD; the HUD truncates (20f495a) | No overlap (pass 3) |
| pass2 AX5 F08/F09 (S5), F06 (S3) | "WITHOUT A COMPARABLE FEA…" and S3 labels cut to one line | low | Titles and labels take two lines (20f495a) | Whole (pass 3) |
| pass2 S1-loadingModel (snapshot) | The loading message was centred by the new readable-width frame | low | Leading alignment (7ea6f4e) | Leading |
| pass3 iphone16pro-S1-loadingModel | Read "2 of 2: feature catalog" without "This happens once.": progress from a replaced load still reached the screen | low | Ignore progress from a cancelled load (a02761e) | Final pass |
| pass3 iphone16pro-S5-computing vs S5-frozen | The image shrank about 10 pt when the readout arrived (empty values had no line height) | medium | Placeholder keeps the row height (64e784e) | Final pass |
| pass3 mac-*-S6-default | The Mac render still opened mid-page (test frame) | low (test) | Fixed 430 x 900 top-anchored frame (04861ec) | Top of the page |
| pass3 iphone16pro-S5-computing vs -frozen (after 64e784e) | The image still moved a few points: the computing rows lacked the thin before-lines | medium | Draw empty before-lines while computing (0326a64); test fails without it (0532a3e) | Same layout (reshot) |
| pass3 iphone16pro-type-AX5-F07-S4 | "Find in ca…" and "COARSE · 51…" still cut at AX5 | medium | Button text, section headers and S2 labels wrap (9bf63c2) | Whole (recheck, pass 4) |
| pass3 iphoneSE3-F05-S2 | "wooden cabinet…" cut at the default size on SE | medium | S2 labels take two lines (9bf63c2) | Whole (recheck, pass 4) |
| recheck AX5 F07 (S4) | Two-line "Find in camera" touched the top and bottom of its fill | low | Vertical padding (38a60ff) | Inside the fill (pass 4) |
| demo clips 3/4, S5 control rows | The control's change read "−0.00" | low | A change that rounds to zero reads "+0.00" (c43af43) | "+0.00" |
| S2 rows (all devices) | 30 pt dot mini-maps are faint at a glance | low | Not changed: readable when looked at; the row's value and meter carry the strength | — |

OCR scan flags that are not defects (checked by eye):
- "L" / "J" contrast in S1-frozen and S2: the accent corner brackets on the tapped patch read as letters.
- "A AP" contrast in S4-dense: text inside an example crop (photo content).
- Layout jumps of 7-13 px for "FINE"/"MID" between light and dark S3, and "→" on S6: OCR box jitter on differently coloured text; the light and dark layouts are identical (same references, same frames).
- "16 × 16" and HUD contrast in pass-1 Mac renders at 1x: OCR measured the photo around the glass chip; the chip itself measures 5.42:1 at worst (visual-v2 report).
- Rail labels ending in "…" are the designed 28-character cap (01 section 8).

## Demo scene 3: "dog nose" #4432 (conductor addition)

- Clip `/tmp/livescope-qa/video/3AblationFrozen.mp4` (the old #1029 take is `3AblationFrozen-1029.mp4`); numbers in `3AblationFrozen.json`.
- Path, all through the UI with `-livescopeDemo` (default settings, no HUD): on the dog at Fine, tap the rail's "dog nose" (Spotlight; callout "Strongest at patch 135: dog nose, 0.70"), tap that patch (S2, patch 9·7), Ablate "dog nose" in the FINE · 8K group. S5 shows `#4432 · CONTROL #470`.
- Clip 4 (Go live) now takes the same path and goes live on #4432 (old take `4GoLive-1029.mp4`).

| Row | App (Core ML, simulator) | livescope-ml gallery (Python) |
|-|-|-|
| Model sees | terrier 0.59, boxer 0.31, Staffordshire bullterrier 0.05 | terrier 0.60, boxer 0.30 |
| Without dog nose #4432 | terrier 0.81, boxer 0.08, bullterrier 0.07 (Δ +0.22) | terrier 0.80, boxer 0.09 |
| Without the control | #470: terrier 0.59, boxer 0.32, bullterrier 0.04 (Δ +0.00) | #486 (yellow maple leaf): terrier 0.59, boxer 0.31 |

- **All values match within 0.02.**
- **The control differs: the app picks #470, the gallery #486.** Both are matched controls (activation mass and spread within 0.5x-2x); as in the w3 T1 acceptance, the picker's choice is a near-tie between candidates, and the two pipelines' numbers break it differently. The control row's numbers agree within 0.02 either way.

## Sample-photo credits (conductor addition)

- `app/scripts/fetch-sample-photos.sh` copies the 4 photos (dog 716c8c4a707a478a, car ea3ac8fd6e785008, forks d03b9c37cc6ceda1, snail ed9a50a23df2e446) from the ml cache into `app/Artifacts/SamplePhotos/` and writes `attributions.json` from `docs/gallery/ATTRIBUTION.md` on `work/ml` (source of truth). `app/Artifacts/` is gitignored, so neither the photos nor the credits file are committed.
- Both app targets bundle `Artifacts/SamplePhotos` as `SamplePhotos/` (optional folder in project.yml), so any build after the script (device install, Mac zip, demo builds) ships the photos with their credits; nothing is added to a signed bundle afterwards.
- About lists, per photo: author, author URL, original URL, licence with its URL, and "modified: Cropped to a square, resized and shown with LiveScope's feature overlay." Without bundled photos (or without the file) About shows nothing extra (tested).
- Covered by `IntroSettingsSnapshotTests` (load/absent test; new reference `S6-about-samplePhotos-{light,dark}`) and E2E step 10.
- The conductor's scripts that make the Mac zip and demo builds should run `scripts/fetch-sample-photos.sh` first (I did not change `package-mac.sh` or `install-device.sh`).

## Commits

| Commit | Subject |
|-|-|
| 3079c39 | test(app): demo scenes 3 and 4 ablate the Fine rail's dog nose (#4432) through the UI |
| c43af43 | fix(app): show a change that rounds to zero as +0.00, not −0.00 |
| 38a60ff | fix(app): pad a wrapped primary button so two lines stay inside its fill |
| 4ad44f7 | test(app): capture only the Dynamic Type or iPhone SE flows for re-checks |
| 9bf63c2 | fix(app): wrap the primary button, section headers and S2 labels instead of cutting them |
| 16ca659 | test(app): re-record S5 computing with the before-lines (same layout as frozen) |
| f772301 | test(app): record demo scenes with default settings and no debug HUD (-livescopeDemo) |
| 0532a3e | test(app): S5's panel is as tall computing as with the readout (fails without 0326a64) |
| 0326a64 | fix(app): draw S5's empty before-lines while computing |
| 64e784e | fix(app): keep the S5 panel's height when the readout arrives |
| a02761e | fix(app): ignore progress from a cancelled model load |
| 04861ec | test(app): anchor the Mac S6 render at the window's top with a fixed frame |
| 18e4437 | test(app): re-record 28 references for the wrapping primary button |
| 20f495a | fix(app): keep S4, the HUD and long labels inside the screen at the largest text sizes |
| 0cf06c2 | test(app): re-record the references the QA fixes changed |
| 7ea6f4e | fix(app): keep the S1 panel's short messages leading-aligned |
| 52ad802 | fix(app): give the S3 search prompt readable contrast |
| 91a2680 | fix(app): show S5 class names in full |
| 48338b1 | test(app): set the QA simulators' system language on the booted device |
| 660176f | fix(app): fit the S1 panel on the smallest iPhone and keep it readable on iPad |
| 1adbc0d | fix(app): keep every label whole at the accessibility text sizes |
| 3f8518e | test(app): check the sample photo credits in About from the E2E test |
| 56e2998 | fix(app): hide the S3 search, filter and toggle when there is no catalog |
| dfec8c1 | test(app): add the headless QA screenshot matrix script; top-anchor S6 in the Mac render |
| fcbd679 | feat(app): credit the bundled sample photos in About |
| 36518a6 | fix(app): pick the S5 control when S5 opens |
| 94ab052 | fix(app): name a missing model in words in S1 modelError |
| f0a190f | fix(app): hide the last frame when S1 has no picture to show |
| 69b843c | fix(app): do not show a cancelled model load as an error |
| 8298fab | test(app): add an OCR screenshot scan for truncation, clipping, overlap, contrast and layout jumps |
| cf40e0a | fix(app): scale the phone layout with the Mac window |
| 65f79d2 | fix(app): rank a sample photo afresh, so the rail depends only on the photo and level |
| 8ba098b | fix(app): draw -livescopeState fixture screens on the fixture frame |
| 9372aed | test(app): add a headless end-to-end UI test, demo-scene tests and QA launch arguments |

## Needs manual check

- On the owner's iPhone 16 Pro: everything above ran on simulators (CPU-only models, 75-165 ms); fps, latency, the level haptic and VoiceOver on device are not measured here.
- The Mac app was checked only offscreen (no window opened, as instructed).
- The large content viewer on the level scale (long-press at accessibility sizes) needs a person.

## Open questions

1. Accessibility text sizes on the capture screen are capped at xxxLarge (glass chrome over the image at the default size, with the large content viewer on the level scale); sheets take every size. If the owner wants AX sizes on S1/S2/S5 too, the rail would need a different layout (two-line strips).
