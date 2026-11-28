# LiveScope w4-ship: video, writeup, README, submission

- Status: draft (design v1.2-draft; refined before its milestone; awaiting owner go; starts after M3)
- Spec: docs/design/livescope-design.md (part 08, 09 sections 2 and 5)
- Date: 2026-11-28
- Owner: conductor, with the owner for capture and every publishing step
- Base: `main` after the w3 merges

## Goal
Submit LiveScope by 12/20 22:00 KST (deadline 12/21 14:00 KST, https://arbiter-hacks-v1.devpost.com/) with a 2-3 minute video on YouTube or Vimeo, a writeup in the Devpost structure, a README with the gallery and attribution, and release assets.

## Context
- Video, writeup and README plan: [08-demo-and-writeup.md](../design/08-demo-and-writeup.md). The Remotion skeleton exists from w2-video; rehearsals happened on 12/11 and 12/16; the voice-over decision was made on 12/16.
- Numbers come from w3-ml `results.md`, `numbers.json` and the device-check reports; nothing is typed in by hand.
- The iPhone build was reinstalled on 12/17 (ADR-022).

## Scope
- In: capture checklist, real takes into the Remotion project, stills for approval, final render, writeup text (`docs/writeup.md`), README, prior-art check for the G3 claim, GitHub Release with the release set and the unsigned Mac zip, repo visibility, submission form text.
- Out: feature work (code freeze 12/19 18:00 except fixes approved by the owner).
- Touches: `README.md`, `docs/writeup.md`, `asset/livescope-video/**`, `docs/plans/livescope-w4-ship.report.md`.

## Tasks
1. [ ] T1 Capture checklist for 12/18 (3 object-centred scenes with original top-1 >= 0.6, freeze-then-ablate for the causal shots, phone settings: Do Not Disturb, brightness, no case, stand). Acceptance: checklist in the report; the owner confirms the takes.
2. [ ] T2 Drop takes into the skeleton; stills of all 8 shots for approval. Acceptance: stills approved by the owner.
3. [ ] T3 Final render (after the owner's yes), upload by the owner. Acceptance: 2:00-3:00 long; link in README.
4. [ ] T4 Prior-art search for "live SAE viewer on device" and the writeup (what it does, how we built it, results, what we'd do next). Acceptance: G3 phrasing matches the search; every number links to its source file.
5. [ ] T5 README (plan in 08 section 3): gallery images, video link, unsigned Mac zip instructions, results, credits and licences including Google's no-warranty sentence and the build-start statement. Acceptance: a fresh clone plus the release assets builds the app and runs `demo-image` per the README (checked by the conductor in a temp dir, headless).
6. [ ] T6 Release and submission (each step only with the owner's explicit yes): GitHub Release assets (models, catalog, Mac zip), repo public, Devpost submission. Acceptance: submission confirmation saved in the report.

## Verification
- README commands run in a temporary clone (headless).
- `npx remotion still --no-open` for approval stills; no Remotion Studio and no full render without the owner's yes.

## Open questions
- Open question 4 (repository licence) in [09-schedule.md](../design/09-schedule.md) must be answered before T6.
