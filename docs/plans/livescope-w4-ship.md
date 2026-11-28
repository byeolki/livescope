# LiveScope w4-ship: video, writeup, README, submission

- Status: draft (awaiting design review and owner go; starts after M3)
- Spec: docs/design/livescope-design.md (part 08, 09 sections 2 and 5)
- Date: 2026-11-28
- Owner: conductor, with the owner for capture and every publishing step
- Base: `main` after the w3 merges

## Goal
Submit LiveScope by 12/20 22:00 KST (deadline 12/21 14:00 KST) with a 2-3 minute video, a writeup, a README that lets judges without an iPhone see it work, and release assets.

## Context
- Video and README plan: [08-demo-and-writeup.md](../design/08-demo-and-writeup.md). Film rules: white stage, real app screens, flat camera, plain captions; stills first, full render only after the owner's yes.
- Numbers come from w3-ml `results.md` and the device-check reports; nothing is typed in by hand.

## Scope
- In: capture plan and shot checklist, Remotion project in `asset/livescope-video/` (its own folder, own deps), stills for approval, final render, writeup text, README, GitHub Release with the release set and the Mac build, repo visibility, submission form text.
- Out: feature work (code freeze 12/19 18:00 except fixes approved by the owner).
- Touches: `README.md`, `docs/writeup.md`, `asset/livescope-video/**`, `docs/plans/livescope-w4-ship.report.md`.

## Tasks
1. [ ] T1 Capture checklist for 12/18 (scenes, takes, phone settings: Do Not Disturb, brightness, no case, stand). Acceptance: checklist in the report; the owner confirms the takes.
2. [ ] T2 Video edit with stills per shot for approval. Acceptance: stills of all 8 shots approved by the owner.
3. [ ] T3 Final render (after the owner's yes), upload by the owner. Acceptance: 2:00-3:00 long; link in README.
4. [ ] T4 Writeup (outline in 08 section 2). Acceptance: every number links to its source file.
5. [ ] T5 README (plan in 08 section 3), credits and licences. Acceptance: a fresh clone plus the release assets builds the app and runs `demo-image` per the README (checked by the conductor in a temp dir).
6. [ ] T6 Release and submission (each step only with the owner's explicit yes): GitHub Release assets, repo public, submission form. Acceptance: submission confirmation saved in the report.

## Verification
- README commands run in a temporary clone (headless).
- `npx remotion still` for approval stills; no Remotion Studio and no full render without the owner's yes.

## Open questions
- Open questions 1, 3, 4, 5 and 9 in [09-schedule.md](../design/09-schedule.md) must be answered before T6.
