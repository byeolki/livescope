# Visual direction (w1-app T7, ADR-030)

**Approved: direction A "Instrument"** (owner, 2026-11-29; ADR-043). w2 screens use A's layout and the tokens below.

Every still is rendered by `ImageRenderer` in a unit test (no app launched): iPhone 402x874 pt from the iOS Simulator test run, Mac 430x900 pt from the macOS run, light and dark, saved as JPEG (quality 85). The camera area is the real offscreen Metal renderer drawing the stub fixture frame with the exact Spotlight heatmap of the feature with the highest `featureMax` (stub SAE, so features and labels are random; "Feature #id" is the unlabelled fallback). `contact-sheet.jpg` puts A's 8 stills side by side.

A "Instrument": camera full-bleed on top, the 5-chip rail on a page panel below it; the rail panel and sheets follow the system appearance. Chosen because rail labels stay legible on any scene, light and dark both show (house-style 21), and the camera keeps its full width.

The rejected alternative, B "Viewfinder" (everything floating over the camera, live view always dark), is kept only in git history: its stills were removed from the tree after the decision (see the commit that adds this approval note).

Shared tokens (`app/Packages/LiveScopeKit/Sources/LiveScopeUI/DesignTokens.swift`):
- Type: system font; title 20 semibold, headline/body 15, label 13 medium, caption 11 medium, numbers with monospaced digits.
- Spacing 4 / 8 / 12 / 16 / 24 / 32; radii chip 12, control 10, sheet 20, crop 6.
- Rail chip: 100 pt tall, 36 pt crop, 2-line label (max 28 characters, tail truncation), 3 pt strength bar in the slot's Map colour; the selected chip adds a 2 pt border in that colour, so colour is never the only cue.
- Map palette: Okabe and Ito's colour-blind-safe set (orange, sky blue, bluish green, yellow, reddish purple), one hue per rail slot.
- Spotlight colour map: deep indigo to pale yellow interpolated in OKLab, lightness rising monotonically; alpha = strength x smoothstep(0.1, 0.4, v), so weak noise stays invisible.
- Surfaces: light page #F6F6F6 / white / #F1F1F1; dark deep neutral #111215 / #1C1E23 / #26282E with hairlines instead of heavy shadows. One accent (indigo #3F41D9, lightened to #7E81FF in dark) means only the primary action ("Resume").
- Chrome over the camera: black 48% capsules with white text, identical in both appearances (01 section 8).

Known gaps in these stills:
- The stub frame is landscape (1280x720), so on iPhone the area above and below the analysed square is black; a real portrait camera buffer fills it, dimmed to 75%.
- Top bar, rail and inspector are mocks for direction only (built in w2-app after approval); w1 ships the frame, Spotlight, HUD and the six S1 states.
- No real-app reference boards were collected (house-style "first draft" step 2); reference apps to compare against are Apple Camera, Halide and Apple Measure.
