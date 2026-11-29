# LiveScope w3-app report (signing, T1-T3, T5)

- Plan: [livescope-w3-app.md](livescope-w3-app.md) (draft, approved to proceed by the conductor)
- Branch: `work/app` (rebased on `origin/main` c8ea14e), local commits only, not pushed
- Date: 2026-11-29
- Status: **A (signing) done; T1, T2, T3 and T5 done.** T4 (stabiliser tuning) and T6 (capture build) need the owner's device data and were skipped as instructed. One acceptance item is open: the absolute original-row readout differs from the w1-ml demo image by up to 0.031 (see T1).

## A. Signing (owner team K238X2NK58)

- `xcodebuild build -scheme LiveScope -configuration Debug -destination 'generic/platform=iOS' -allowProvisioningUpdates` succeeds:
  - signing identity "Apple Development", profile "iOS Team Provisioning Profile: me.byeolki.livescope.ios";
  - no bundle-id clash, so `project.yml` is unchanged.
- **The team is a free (Personal) team.** Its profile expires 7 days after creation (this one on 12/6). Installs must therefore be renewed within 7 days by running the install command again; ADR-022 already plans the 12/17 reinstall. The profile already lists one registered device.
- `scripts/install-device.sh [<artifact-set>]` is the owner's one command:
  - **Refuses without a real iPhone.** It needs a connected, paired iPhone, either cabled or with a live tunnel. `devicectl` also lists simulators (transport `sameMachine`); those are excluded. If several qualify it prefers an iPhone 16 Pro, and `LIVESCOPE_DEVICE=<udid>` overrides the choice.
  - **Checks Developer Mode** and says how to turn it on.
  - **Builds, installs and guides.** It builds for that exact iPhone with `-allowProvisioningUpdates` (which registers the device if needed), checks the bundle, installs, then prints the one-time "trust the developer" step and the numbered script.
  - **Default set:** without an argument it installs whatever is in `app/Artifacts`; the confirmed layer-11 set is installed now.
  - Checked here: the refusal path. The install itself was not run, as instructed.
- `scripts/build-mac.sh` builds `LiveScopeMac` signed by the team (verified: `TeamIdentifier=K238X2NK58`, `codesign --verify --strict` passes, sandbox + camera entitlements, no network entitlement) and only prints the launch command.
- New helper `scripts/signing-team.sh` reads the team from the gitignored xcconfig and fails with the fix if it is missing.
- What the owner must do on 12/2: connect and unlock the iPhone, trust this Mac, turn on Developer Mode if asked, run `app/scripts/install-device.sh`, and the first time trust the developer under Settings > General > VPN & Device Management.

## Summary

| Task | Result |
|-|-|
| T1 Ablation + control + CausalEngine | Core: `Ablation` subtracts `z_pf * d_f` over the full column, patch tokens only. `DecoderDirections` reads `decoder.f16`. `ControlPicker` keeps the control active, not dense and not `f`, with `featureSum` and `featureCount` both within 0.5x-2x, nearest on mass. `ControlHold` re-picks at most every 2 s. `RandomDirection` is SplitMix64 + Box-Muller, deterministic per feature, with the decoder row length 1/c. `CausalReadout` softmaxes; `ReadoutDisplay` pins rows for at least 1 s with 250 ms smoothing, and frozen numbers are exact. Engine: the `CausalEngine` actor builds the batch-3 fp16 input and runs the tail once; `readoutIfIdle` skips while busy (live). Residual width and token offset are named contract constants. |
| T2 S5 | Over the camera area: Back, the feature chip with "Change" (picker of the frame's top features), and "Go live"/"Freeze". The exact Spotlight of the feature is drawn. Rows: "Model sees", "Without <feature>", and "Without a comparable feature" or "Without a random direction" (never empty). Each row shows the original's top-3 classes with bars and the top-class change. States: `frozen`, `live`, `inactive` (copy + up to 4 crops), `computing` (labels, empty bars, no spinner) and `tailError` (reason; heatmap keeps working). "Ablate" is on every S2 row (frozen readout) and in S4 (live). Back returns to where S5 was opened. Hold-to-compare is a Tier A cut and was not built. |
| T3 S0 + S6 | `LaunchFlow` (Core): the first launch opens S0 and never prompts; "Start microscope" is the only path to the camera prompt; later launches open S1. S0: wordmark, the sentence, a Map still, "Start microscope", "Try sample photos". S6, persisted: overlay strength (shape-drawn slider, 0.3-0.9, default 0.6, VoiceOver adjustable), Show HUD, Show unlabelled (rail, inspector), debug-only stabilisation Off, Show intro again. About: 4 paragraphs, one diagram, credits per 12-licensing (DINOv2 Apache-2.0 "converted to Core ML and split after block 11 (a modified work)", COCO not redistributed, Open Images CC BY 2.0 with Google's no-warranty sentence verbatim, Qwen3-VL, ImageNet/WordNet), the photo-credit list from `attributions.json` (pushed, lazy), and build info (contract, SAE id, layer, version). A gear joins the S1 top-bar capsule. |
| T5 | VoiceOver rail text pinned by a test; every icon-only control has a label (the rotor is a Tier A cut). **SC10 met: `pendingStates` is empty** and every state of 01 section 7 has light and dark references; contact sheets of all 26 states are in [livescope-w3-app.shots/](livescope-w3-app.shots/). **SC11 met: the iOS Release app installs at 94.2 MB** (budget 150): encoder 44.0, catalog 42.2, tail 4.9, top-k < 0.1 MB (`scripts/size-report.sh`). The Mac app is 94 MB (w2 T8). |

Also in these commits:
- **Capture tooling:** a debug `-livescopeScenario "sample=N;level=…;then=inspect|browser|detail|ablate"` launch argument. It made the owner's screenshot set (`/tmp/livescope-shots/INDEX.md`) with real models and no UI automation.
- **Bug fix:** a sample photo selected while the models were still loading was drawn but never analysed; it is now delivered again once they load.

## T1 acceptance against w1-ml

Reference: `artifacts/4addb00fe6ff/demo-images/fixture-frame-fine.png`, the same fixture frame. Its numbers are read from the image, at 2 decimals.

| | app (shipped fp16 Core ML) | w1-ml image |
|-|-|-|
| top 3 | digital clock, envelope, cash machine | same |
| original | 0.279 / 0.129 / 0.067 | 0.26 / 0.16 / 0.06 |
| change without #6368 | +0.009 / −0.006 / +0.007 | +0.01 / −0.01 / +0.01 |
| change without #1648 | −0.020 / +0.023 / −0.002 | −0.02 / +0.03 / 0.00 |

- **The edit agrees.** The changes the edits cause agree within 0.02 (tested). That is the part this code owns.
- **The absolute original row does not.** It differs by up to 0.031 ("envelope"), so the plan's "original-row probabilities within 0.02" fails.
  - The gap is the same with ANE or CPU and with vImage or PIL preprocessing, so it is not in the app's edit or preprocessing. Most likely the image was computed with PyTorch fp32 rather than the shipped fp16 models.
  - It is kept visible as a `withKnownIssue` test, not loosened. **Question for livescope-ml: which model and precision produced the demo image?**
- **The control choice is a near-tie.** The app picks #250, w1-ml picked #1648. Both satisfy the 0.5x-2x windows (tested); #250 is nearer on mass in the app's fp16 numbers (Δ3.9 vs Δ7.9), and with PIL input the app also picks #1648.
- **Named top-1 on owner photos is not run.** `ml/tests/fixtures/owner-photos/` still holds only its README (ADR-040).

## Tests

| Command | Result |
|-|-|
| `cd app/Packages/LiveScopeKit && swift test` | pass: 129 tests / 30 suites (1 known issue, above) + 29 / 12 snapshot and UI tests |
| `xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,id=76755624-BEF1-4B6F-84BD-341712722A46'` | pass: same counts, references compared at 0.03% |
| `scripts/size-report.sh` (iOS Release archive, team-signed, nothing installed) | 94.2 MB, SC11 pass |
| signed device build, `install-device.sh` refusal, `build-mac.sh` | as in section A |

New tests:
- `AblationTests` (9), `CausalReadoutTests` (4), `CausalAcceptanceTests` (3, layer-11 set);
- S5 ×5, S0, S6 snapshots, each light and dark;
- `LaunchFlowTests` (4), including "the first launch always opens the intro, whatever the camera state";
- About credits content; rows-drawn guards for S6; `AccessibilityTests`; `CaptureScenarioTests`.

## Choices made inside the spec

1. S5 replaces S1's chrome over the same camera area instead of being a separate screen, so the frozen frame and its Spotlight stay exactly where they were.
2. The S5 feature picker lists the rail first, then the strongest features by `featureMax`, 8 in total.
3. The S0 still is the stub fixture frame with its Map until the owner's sample photos exist; the 4 Open Images photos were not committed (owner instruction).
4. The S6 page scrolls in the app; its snapshot renders the same content plainly from the top and clips the rest, because `ImageRenderer` leaves scroll content out (a pixel guard prevents a blank page).
5. Photo credits are a pushed lazy list, since the real catalog has thousands of entries; About shows the count.
6. `house-style` could not be loaded in this session (the skill list changed mid-session); the approved direction-A tokens (ADR-043) and the week-1 house-style principles were applied.

## Needs manual check

- On device (owner): install with `install-device.sh`, then S0 and the camera prompt on Start, S5 frozen and Go live on a real feed (latency of the tail at batch 3), settings persistence, VoiceOver pass.
- T4 stabiliser tuning from the 12/11 and 12/16 HUD counters; T6 capture build and 12/17 reinstall.
- From the owner's screenshots: on the dog, the strongest rail feature ("animal foot or hand") mostly fires on the background and barely moves the readout. A demo should ablate a dog-specific Fine feature such as "dog nose". The forks photo gets weak labels.

## Open questions

1. livescope-ml: which model and precision produced the demo-image readouts (0.031 gap on the original row)?
2. Owner photos for the S0 still, the sample set and the named-top-1 fixtures (ADR-040) are still pending.
