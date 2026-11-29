# LiveScope visual v2 report (direction A "Instrument")

- Request: owner, via the conductor, 2026-11-29: refine the visual design toward a precision optical instrument.
- Branch: `work/app` (rebased on `origin/main` 233a9cb), local commits only, not pushed
- Date: 2026-11-29
- Status: **done, including the conductor's review polish (A-E).** All 8 required changes are in, both suites are green with re-recorded references, and the 10 screens are recaptured after the review pass.

## Changes

| # | Required | What was built |
|-|-|-|
| 1 | Dark capture screen, full-bleed image, chrome on dark glass | S1, S2 and S5 (and S0) always render dark; sheets (S3, S4, S6) follow the system. Top-bar controls, HUD, labels and the callout sit on `Palette.glass`, a solid 80% near-black with a hairline edge. A solid fill rather than a blur material keeps text contrast over a white photo and renders in snapshots. |
| 2 | Map as a dot field; Spotlight glow, contour and callout; corner brackets; Spotlight exact; renderer parity | **Map:** one dot per patch at the cell centre, radius 0.08-0.28 of a cell and opacity by strength, in the slot's hue over a dark halo. Empty or faint patches (under 15% of scale) keep a faint neutral grid dot, and the photo between dots is untouched. **Spotlight:** still the exact z column, bilinear. The rest of the square dims by 0.75 x strength, the colour map is screened over the active region, and a 1 px contour traces the 0.3 level. **Callout:** a mono label and value on glass, pinned by a hairline leader to the peak patch (`SpotlightCallout`, from `SpotlightOverlay.peak`). **Brackets:** four corner brackets frame the analysed square, with a "16 × 16" mono tag. Dots, glow and contour live in the one shader that `LiveFrameRenderer` and `OffscreenFrameRenderer` share. Brackets and callout are SwiftUI over the frame in both. |
| 3 | Rail as compact readout strips | Five 44 pt strips: mono slot index, 28 pt crop, label, mono value and a 1.5 pt meter in the slot's hue. The Spotlight strip shows its index in the accent with an underline. Empty reserved slots keep their index and a dashed hairline. Level-reserved slots, the stabiliser and hysteresis are unchanged. |
| 4 | Level tick scale | Minor and major ticks, "COARSE MID FINE" in mono small caps over 512 / 2K / 8K, and an accent index line on the selected stop. It slides with a no-bounce spring and jumps under Reduce Motion. Tap or drag snaps to the nearest stop. On iOS it plays a `sensoryFeedback(.selection)` detent on change, and nothing on Mac. VoiceOver reads one adjustable element: "Feature level, Fine, 8192 features". |
| 5 | Film strip and shutter | Square sample frames with hairline edges and mono indices; the selected frame and index are in the accent. A circular shutter-style toggle (ring and disc, camera glyph, label "Use camera") replaces the purple pill. |
| 6 | Tokens | `DesignTokens.swift`: SF Pro text styles for words, SF Mono (`.monospaced`) for every number. On iOS the styles keep Dynamic Type; each size equals its style's default, so the Mac uses fixed sizes with the same layout. One warm amber accent (dark `#FFB345`, light `#985600`) and neutral greys. Map hues are OKLCH L 0.78, C 0.085 at hues 245/190/140/105/15. Spotlight runs umber to amber to pale warm. New groups `Instrument` and `Radius.glass`, plus `glass*`, `instrumentMark` and `thumbnailEdge`. No purple or indigo is left in the sources. |
| 7 | S2-S5 in the same language | Mono small-caps `SectionHeader`s throughout. 16 x 16 dot mini-maps of where the feature fires on this frame (`FeatureFrame.firing(of:scale:)`): S2 has one per row, S4 one under "In this frame" (only when active), and S5 one in the accent beside the ablated feature. S5 rows draw the original as a thin "before" line over the new bar, with mono numerals; the feature row's Δ is in the accent and the control's Δ is grey. S3 has mono level tabs with an accent underline, a square check box and mono id/frequency lines. |
| 8 | HUD | Off by default in Release, unchanged. In Debug, one tiny mono line (11 pt, 62% white) on a glass chip sits in the analysed square's bottom-right corner, opposite the "16 × 16" tag (review A). The SC7/SC8 counters add a second line only when the new debug setting "Stability counters in the HUD (debug)" is on. `AppSettings.showsStabilityCounters` defaults to off, and settings saved before it existed still decode. |

Kept:
- Dynamic Type on iOS labels.
- VoiceOver labels and actions; the rail text is unchanged and still pinned by its test.
- Reduce Motion fallbacks: strips fade, and the level index jumps.
- The Mac target, with the same layout.
- The S2 inspector's patch outline became accent corner brackets with a dark halo.

## Commits

| Commit | What |
|-|-|
| 05365c6 | feat(app): draw the Map as a dot field and the Spotlight as a glow with a contour |
| bf6c870 | feat(app): add per-patch firing and a stability-counter setting to the core |
| 80b628b | feat(app): restyle every screen as a precision instrument (all views, tokens, 64 re-recorded references, review stills) |
| 49e75d6 | docs(plans): report visual v2 (instrument direction) |
| faa50c9 | feat(app): polish the instrument screens after review (review A-E, 52 changed references) |
| (this) | docs(plans): update the visual v2 report for the review polish |

## Tests

| Command | Result |
|-|-|
| `cd app/Packages/LiveScopeKit && swift test` | pass: 133 tests / 31 suites + 31 / 13 snapshot and UI tests |
| `xcodebuild test -scheme LiveScopeKit -destination 'platform=iOS Simulator,id=76755624-BEF1-4B6F-84BD-341712722A46'` | pass: same counts, references compared at 0.03% after a deliberate re-record |

**New or changed tests:**
- Dot field:
  - each patch draws one dot at its centre in its hue, and pixels between dots stay exactly the photo;
  - an empty patch keeps a neutral grid dot;
  - radius grows with strength, and patches below the threshold keep only the grid dot.
- Spotlight:
  - glow value and the 0.55 dimming of cold patches;
  - a contour pixel at the 0.3 crossing;
  - weak activations get no glow;
  - mirroring.
- Cross-fade expectations moved to the dot colour.
- `FeatureFiringTests`, and the settings migration test.
- `InstrumentTests`: callout on the peak patch with value, nil when silent; dictionary sizes.

**References.** All 64 were re-recorded on purpose, and I looked at each group.
- The rail snapshot now spans 5 strips, so it is taller.
- S2 renders dark in both appearances because the inspector is part of the always-dark capture screen.
- The inspector "rows are drawn" guard threshold moved from 5% to 2%. Instrument rows are lines and text, not filled cards; the fixture's rows change 4.8% of the panel, and an undrawn list changes 0%.

**Review stills.** They are in [livescope-visual-v2.shots/](livescope-visual-v2.shots/). The run that writes them also rewrites the w1 visual-direction stills; those were restored and are unchanged.

## Contrast (text on its rendered background)

Computed with WCAG 2 relative luminance from the token values. Translucent text and glass are composited over the actual surface beneath; glass is measured over a white, a mid-grey and a black photo. All text pairs pass 4.5:1.

| Pair | Ratio |
|-|-|
| primaryText (white 93%) on panel `surface` | 16.14:1 |
| secondaryText (white 62%) on panel `surface` | 7.58:1 |
| secondaryText on `raised` | 7.24:1 |
| accent amber on panel `surface` | 10.43:1 |
| near-black `onPrimaryFill` on amber `primaryFill` (every filled primary, light and dark sheets alike) | 11.07:1 |
| glassText on glass over a white photo | 9.91:1 |
| glassSecondaryText on glass over a white photo (worst case: level labels, HUD, "16 × 16") | 5.42:1 |
| accent on glass over a white photo (selected level, callout value) | 6.24:1 |
| glassSecondaryText on glass over a black photo | 7.76:1 |
| light sheets: primaryText on white | 18.36:1 |
| light sheets: secondaryText on white / on `raised` | 5.74:1 / 5.03:1 |
| light sheets: accent `#985600` on white / on `raised` | 5.70:1 / 5.00:1 |

Not text and not measured as text:
- The 1.5 pt meter lines, ticks, grid dots and dots (graphics; dots carry a dark halo).
- The disabled "Show unlabelled" check box (disabled controls are exempt).

The empty-slot index was dimmed to 37% white in the first pass; it now uses `secondaryText` (7.58:1).

## Shots

Real layer-11 set `4addb00fe6ff` (contract 2), Debug iOS Simulator build of `work/app` faa50c9, iPhone 16 Pro (iOS 26.5),
headless capture (`simctl create/boot/install/launch/io screenshot` on a throwaway simulator, deleted afterwards;
Simulator.app never opened, no camera). Sample photos: the same 4 Open Images CC BY 2.0 images from the ml cache,
copied into the built app only (not committed). Screens that need a tap were opened with the same debug launch
argument `-livescopeScenario` paths as v1. Debug build: the HUD is one tiny line in the square's bottom-right corner,
opposite the "16 × 16" tag; the SC7/SC8 counters are off (they now need their debug setting); "0 fps" is expected on a
single still. The image is exactly the analysed square and the panel starts directly under it. Pass 1 (before the
dot-field iteration) is kept in `/tmp/livescope-shots-v2-pass1/` for comparison.

| File | What it shows | Labels that appear |
|-|-|-|
| 01-S1-dog-coarse.png | S1 sample mode, dog photo, Coarse; dot-field Map, readout-strip rail, film strip and shutter | animal foot or hand 1.00, animal nose 0.49, animal flank 0.45, car roof 0.44, cheek area 0.39 |
| 02-S1-dog-mid.png | same at Mid | furry animal skin 0.98, animal nose 0.26, eye region 0.25, animal foot or hand 1.00, animal nose 0.49 |
| 03-S1-dog-fine.png | same at Fine | dog nose 0.23, dog's eye 0.21, dog's shoulder area 0.19, animal foot or hand 1.00, furry animal skin 0.98 |
| 04-S1-car-mid.png | S1 sample mode, car photo, Mid | car front bumper, windshield wiper blade, animal eye, car roof, train wheels and undercarri… |
| 05-S1-forks-mid.png | S1 sample mode, forks photo, Mid | wooden post or beam 1.00, food texture 0.89, knife handle 0.29, seat cushion 0.77, car roof 0.69 |
| 06-S2-dog-inspector.png | S2 inspector on the frozen dog frame, patch 10·10, accent brackets on the patch, 15 active features grouped by level, each row with a dot mini-map, mono value, 2 crops and an ABLATE capsule; Resume is the one amber primary | Coarse: animal nose 0.92, edge of food item 0.23, cheek area 0.16, wooden cabinet door 0.16, animal fur 0.13; Mid: dog nose 0.83, animal nose 0.45 (continues below the fold) |
| 07-S3-browser.png | S3 feature browser (system appearance: light), mono level tabs, check box, rows (no bullets) with level, id and frequency | car roof #371, red fruit clusters #77, animal foot or hand #161, piece of food #59, ceiling corner #23, digital display screen #250, water surface texture #72, sports ball #496, animal fur #93, person's lower body #7, edge of food item #265 |
| 08-S4-detail.png | S4 detail of #346 (Coarse) active on the dog: confidence copy, "In this frame" mini-map ("26 / 256 patches fire"), 4 crops in one row near native size, mono catalog numbers, ABLATE capsule + amber "Find in camera" with near-black text | animal nose ("Label checked on 16 held-out examples and 16 look-alikes: 75% right"; 3% of patches; p99 17.7) |
| 09-S5-dog-ablate.png | S5 frozen on the dog, ablating the strongest rail feature: Spotlight glow with its contour and the callout "animal foot or hand 0.98" on the peak patch; 44 pt "Go live"; mini-map in the accent; before/after bars | readout: American Staffordshire terrier 0.59 / boxer 0.31 / Staffordshire bullterrier 0.05; without the feature 0.60 / 0.31 / 0.04 (Δ +0.01); without a comparable feature (#3) 0.60 / 0.30 / 0.05 (Δ +0.01) |
| 10-S1-dog-fine-dark.png | S1 on the dog at Fine with the system in dark mode: identical to 03, because the capture screen is always dark now | same as 03 |

Observations:
- The photo stays readable under the dot field; weak firing (under 15% of a feature's scale) keeps only the faint grid dot.
- The accent marks only the selected level, the selected sample, the selected patch, the Spotlight callout value and the one primary action.
- The S5 effect is still small for this auto-picked feature (it fires on the pavement); a demo should ablate "dog nose" at Fine.
- Model latency on the simulator is 80-145 ms (CPU only, no Neural Engine); not a device number.

## Review polish (conductor, after pass 2)

Answers: S0 stays dark; the rail stays one column.

| # | Asked | Done |
|-|-|-|
| A | HUD in the square's corner; no black band | The camera area is exactly the analysed square, right under the status bar. The panel starts directly under it and takes the remaining height. The debug HUD is an 11 pt mono, 62%-white glass chip in the square's bottom-right corner, on the same baseline as the "16 × 16" tag. |
| B | Remove decorative bullets | Gone from S2 and S3 rows (they meant "label checked", not the feature colour). An unchecked label is now set in `secondaryText`; S2 and S3 rows say "Label not checked" as a VoiceOver hint. |
| C | Ablate as a control | `AblateButton`: mono small-caps "ABLATE" in a 26 pt hairline capsule inside a 44 pt tap target, identical in S2 rows and S4. |
| D | Primary buttons | `PrimaryButton` fills `Palette.primaryFill` (amber) with near-black `onPrimaryFill` in both appearances (11.07:1); the light-mode brown fill is gone. It is the standard 44 pt control height with 16 pt side padding, so Resume and Go live are no longer slabs. One filled amber primary per screen: Start, Resume, Go live or Find in camera; S1 sample mode has none (the shutter is white). |
| E | S4 examples and numbers | Up to 4 crops in one row at 80 pt (the catalog's crop size) with hairline frames. Catalog values use the new `numericLabel` (13 pt SF Mono), and "In this frame" reads "26 / 256 patches fire" with the numbers in mono. |

References: an iOS compare listed exactly 52 changed references (all S0-S5 states, light and dark). Only those were re-recorded; the rail, S3 noResults/catalogMissing and S6 references are unchanged. I looked at each group. Both suites are green (same counts).

## What was iterated

Pass 1 (kept in `/tmp/livescope-shots-v2-pass1/`), critiqued against the brief:
1. **Dots too heavy on real photos.** Dots reached 0.34 of a cell at 90% opacity, and nearly every patch carried a coloured dot (rail features fire broadly), so the dog's face read as a polka-dot field.
   - Fix: radius 0.08-0.28, opacity `min(1, 1.3 x strength)` scaled 0.55-1 by value (0.78 at the default).
   - Fix: patches under 15% of the feature's scale fall back to the neutral grid dot.
   - Result: the eyes, nose and tongue and the forks are clearly readable in pass 2.
2. **The fourth film-strip index was missing.** A narrow width proposal squeezed it out. `SlotIndex` is now `fixedSize()`, and all four indices show.
3. **The Spotlight glow was too faint next to its contour.** The glow went from 0.8 to 1.0 x strength.
4. **The empty-slot index was dimmed below 4.5:1.** It now uses `secondaryText`.

Checked and left as is:
- **No purple anywhere.**
- **No stock segmented control or pill:** the level picker is the tick scale, the browser filter is mono tabs, toggles are square check boxes, and the slider thumb is an index line.
- **Rail density:** 5 strips in 220 pt, against 100 pt cards plus a gap before.
- **Accent use:** only the selected level, sample and patch, the Spotlight strip index, the callout value, the S5 feature Δ and the one filled action per view. S6 check boxes are on-states, a selected value.

## Skills

- `house-style` could not be loaded in this session ("Unknown skill"); I applied the approved direction-A decisions (ADR-043) and the house-style principles from earlier weeks.
- `apple-native-ui`, `apple-design`, `better-colors` and `write-swift` were loaded and used:
  - sensory feedback on iOS only;
  - springs without bounce, and Reduce Motion jumps;
  - OKLCH ramps and measured contrast pairs;
  - shapes marked `nonisolated` under main-actor default isolation.

## House-style candidates

1. Chrome over imagery is solid dark glass (80% near-black plus a hairline), not a blur material: contrast holds over a white photo and it renders offscreen.
2. One accent, and it means "selected or primary": selection is an accent index or underline, never a filled card.
3. Every number is SF Mono; words stay SF Pro. Section headers are mono small caps with 0.8 tracking.
4. A secondary action that must read as a control is a hairline mono small-caps capsule (like ABLATE), never bare text.
5. Filled primary buttons use one fill and one text colour in every appearance (amber on near-black text); the darker text accent is for text and marks only.
6. Data drawn on an image stays sparse: marks sized by value with a dark halo, and below-threshold values drop to a neutral grid, so the image stays the subject.
7. A view's own appearance colours are read from the forced scheme (`.dark`), not from `@Environment(\.colorScheme)`, when the view forces its children dark; the environment value is the parent's.
8. Text in crowded `HStack`s that must never vanish (indices, values) gets `fixedSize()`.

## Needs manual check

- On device:
  - the level detent haptic;
  - the dot field and glow at 30 fps on a live feed, including whether the callout jitters as the peak patch moves (it only updates when the patch or the rounded value changes);
  - VoiceOver on the level scale.
- Dynamic Type at the largest sizes on the always-dark capture screen: the strips grow with text, which shortens the camera area.
- Whether the owner wants the S3, S4 and S6 sheets dark too; they follow the system as briefed.

## Open questions

None. (Resolved by the conductor: S0 stays dark; the rail stays one column, and the black band is fixed by review point A.)
