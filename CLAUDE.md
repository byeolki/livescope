# LiveScope

Solo hackathon project (Arbiter Hacks V1, General track). Submission deadline 2026-12-21 14:00 KST; judges weigh Technical Execution 35, Innovation & Originality 25, Completeness & Polish 25, Presentation & Demo Clarity 15 (official rules: https://arbiter-hacks-v1.devpost.com/). Everything in this repo must be built during the hackathon: do not copy code from other projects or from prior-art repos (saev, ViT-Prisma, dinov2-coreml); cite any dataset or pretrained weights in the README.

Read `docs/design/livescope-design.md` before changing anything. It holds the decisions, week-1 gates and cut order.

## Layout
- `ml/`: Python (uv). Activation extraction, SAE training, Core ML export, labeling.
- `app/`: Swift (xcodegen). iOS app, later a macOS webcam target sharing the same core.
- `docs/design/`: design (source of truth). `docs/plans/`: one plan and one report per handoff.

## Sessions
Paseo project LiveScope has four workspaces, each with one standing session:

| Workspace | Session | Checkout | Owns |
|-|-|-|-|
| aside | `livescope-aside` (Aside provider, `role=owner-liaison`) | `docs/` (read-mostly) | talking with the owner, planning, review |
| conductor | `livescope-conductor` (`role=conductor`) | main checkout | planning splits, merges, status |
| ml | `livescope-ml` (`role=worker`, `area=ml`) | worktree, branch `work/ml` | `ml/` |
| app | `livescope-app` (`role=worker`, `area=app`) | worktree, branch `work/app` | `app/` |

- The owner talks to an Aside session, which plans and reviews.
- The conductor splits approved plans into tasks, sends them to the workers, tracks them and reports back. It does not write feature code itself.
- Workers implement only inside their own area, write `docs/plans/<slug>.report.md`, and commit locally on their branch. They never push or merge. Before starting a task they rebase on the latest `main`.
- The conductor merges worker branches into `main` and pushes only after the owner approves. Repo-wide files (README, CLAUDE.md, .gitignore, docs/design) change on `main` through the conductor.
- Extra short-lived workers for parallel tasks get their own worktree and are archived when merged.

## Hardware
- Target device: the owner's iPhone 16 Pro. On-device latency and fps can only be measured there; report them as "needs manual check".
- GPU training runs on a rented vast.ai RTX 5090 (paid). Never rent or start a GPU instance without the owner's approval; prepare runbooks instead.
- Large artifacts (datasets, activations, checkpoints, `.mlpackage`) never go into git.
