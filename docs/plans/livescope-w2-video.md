# LiveScope w2-video: Remotion skeleton

- Status: draft (design v1.2-draft; refined before its milestone; awaiting owner go; starts 12/9)
- Spec: docs/design/livescope-design.md (part 08 section 1, ADR-028)
- Date: 2026-11-28
- Worker: a short-lived worker `livescope-video` (label `role=worker`, `task=w2-video`) in its own Paseo worktree from `main`, archived after merge
- Base: `main` after the w1 merge

## Goal
A Remotion project that already has the final structure of the 2:30 film (stage, captions, timing, the numbers card, the 8-shot order with the ablation cold open), filled with placeholder footage, so capture day only drops in real takes.

## Context
- Shot list and order: [08-demo-and-writeup.md](../design/08-demo-and-writeup.md) section 1.
- Owner film rules: white stage, real app screens, flat camera, big plain captions; reference films lend quality, not content. Load `house-style` (its `references/video.md` and `references/film-style.md`), then `saas-product-demo-video`, then `remotion-best-practices` for API details.
- Placeholder footage: composed simulator screenshots (`-livescopeState`, headless) and the snapshot contact sheets from w2-app; no screen recordings of a launched app, no new app code.
- Follows Non-disruptive operation: no Remotion Studio, no full render; stills only via `npx remotion still --no-open`.

## Scope
- In: `asset/livescope-video/` (its own `package.json`, its own deps, `.gitignore` for `node_modules/` and `out/`), compositions for 16:9 at 1920x1080, caption component, numbers card fed from a JSON file (later `results.md` numbers), shot timing, optional voice-over track slot, stills of every shot.
- Out: real takes, final render, upload (w4-ship).
- Touches: `asset/livescope-video/**`, `docs/plans/livescope-w2-video.report.md`, `docs/plans/livescope-w2-video.shots/`.

## Tasks
1. [ ] T1 Project scaffold with pinned Remotion version and a 2:30 master composition split into the 8 shots. Acceptance: `npx remotion still` renders one frame headless.
2. [ ] T2 Caption and stage components per the owner's film style; numbers card reading `numbers.json`. Acceptance: stills of shots 1, 5 and 6 saved under the plan's shots folder.
3. [ ] T3 Placeholder footage wired for all 8 shots; a slot for the optional voice-over. Acceptance: one still per shot; total duration 2:30 checked by a script.
4. [ ] T4 Copy pass: run the copy-tells check from `saas-product-demo-video` on the captions. Acceptance: findings and fixes in the report.

## Verification
- `cd asset/livescope-video && npx remotion still <composition> --frame <n> --no-open` for each shot (headless).

## Open questions
- Voice-over or captions only is decided by the owner at the 12/16 rehearsal.
