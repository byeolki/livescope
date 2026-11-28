# LiveScope

Solo hackathon project (Arbiter Hacks V1, General track). Submission deadline 2026-12-21 14:00 KST; judges weigh technical execution 35, originality 25, completeness and polish 25, demo 15. Everything in this repo must be built during the hackathon: do not copy code from other projects or from prior-art repos (saev, ViT-Prisma, dinov2-coreml); cite any dataset or pretrained weights in the README.

Read `docs/design/livescope-design.md` before changing anything. It holds the decisions, week-1 gates and cut order.

## Layout
- `ml/`: Python (uv). Activation extraction, SAE training, Core ML export, labeling.
- `app/`: Swift (xcodegen). iOS app, later a macOS webcam target sharing the same core.
- `docs/design/`: design (source of truth). `docs/plans/`: one plan and one report per handoff.

## Sessions
- The owner talks to an Aside session, which plans and reviews.
- `livescope-conductor` (Paseo, label `role=conductor`) runs in the main checkout. It splits approved plans into tasks, starts worker sessions, tracks them and reports back. It does not write feature code itself.
- Workers (label `role=worker`, `task=<slug>`) each run in their own Paseo worktree branched from `main`, implement one plan or task, write `docs/plans/<slug>.report.md`, and commit locally. They never push or merge; the conductor merges into `main` and pushes only after the owner approves.
- Keep workers' `Touches` disjoint (for example `ml/` vs `app/`) when they run in parallel.

## Hardware
- Target device: the owner's iPhone 16 Pro. On-device latency and fps can only be measured there; report them as "needs manual check".
- GPU training runs on a rented vast.ai RTX 5090 (paid). Never rent or start a GPU instance without the owner's approval; prepare runbooks instead.
- Large artifacts (datasets, activations, checkpoints, `.mlpackage`) never go into git.
