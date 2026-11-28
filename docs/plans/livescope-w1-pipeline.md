# LiveScope week 1: model pipeline and on-device skeleton

- Status: draft (awaiting owner go)
- Spec: docs/design/livescope-design.md
- Date: 2026-11-28
- Branch: agent/livescope-w1-pipeline

## Goal
Stand up the full LiveScope pipeline end to end with verifiable numbers: a Python package that extracts DINOv2-S-reg patch activations, trains a Matryoshka BatchTopK SAE, and exports a fused Core ML model (backbone + SAE encoder + in-model top-k); and a SwiftUI iOS app skeleton that runs that model on live camera frames and logs latency. GPU training itself runs later on vast.ai; this handoff makes it one command.

## Context
- Contest: Arbiter Hacks V1, General track, deadline 2026-12-21 14:00 KST. Judging weights technical execution, originality, polish. Built from scratch in this new repo.
- Decisions and gates: see design.md (backbone DINOv2-S/14-reg at 224, SAE 384->8192, groups 512/2048/8192, k=32).
- Raw 256x8192 fp16 output per frame is ~4 MB; top-k must happen inside the Core ML graph.
- Prior art for reference only (do not copy code): saev, ViT-Prisma, dinov2-coreml.

## Scope
- In: repo scaffold (`ml/` Python, `app/` Swift), activation extraction, SAE training, Core ML export with parity test, iOS camera + inference skeleton with a latency HUD.
- Out: feature labeling, overlay heatmap polish, Mac target, real GPU training run, any network/server code.
- Touches: whole new repo `~/Developer/byeolki/livescope`.

## Tasks
1. [ ] Scaffold repo: README, CLAUDE.md (English, testing policy), `ml/` with uv/pyproject, `app/` with xcodegen project.yml, .gitignore for weights/data. Acceptance: `uv run pytest` and `xcodegen generate` succeed on an empty test.
2. [ ] `ml/extract.py`: stream DINOv2-S-reg layer-N patch tokens (registers and CLS dropped) from an image folder, sample P patches per image, write sharded fp16 arrays. Acceptance: test on 8 synthetic images yields expected shapes and deterministic output with a fixed seed.
3. [ ] `ml/sae.py` + `ml/train.py`: Matryoshka BatchTopK SAE with config (d_in, groups, k), decoder norm constraint, dead-feature tracking, explained-variance metric, checkpointing. Acceptance: CPU smoke test on synthetic sparse data reaches explained variance >= 0.9 within the test budget; metrics logged to JSON.
4. [ ] `ml/export_coreml.py`: fuse backbone (to chosen layer) + SAE encoder + top-k into one mlpackage (fp16, iOS 17+), outputs `indices[256,k]`, `values[256,k]`. Acceptance: parity test vs PyTorch on 4 images: patch cosine >= 0.99 on activations, top-10 overlap >= 80% (randomly initialized SAE is fine for the test).
5. [ ] iOS app skeleton: AVCaptureSession -> 224 center crop -> Core ML -> per-frame result; on-screen HUD with p50/p95 model latency and fps; bundles the exported model. Acceptance: builds for simulator; unit tests for preprocessing (crop/normalize) and latency stats pass.
6. [ ] `ml/README` runbook for vast.ai: exact commands to extract ImageNet activations, train, export, with expected disk/time. Acceptance: commands match the CLI flags in the code (checked by a test that parses `--help`).

## Verification
- `cd ml && uv run pytest -q`
- `cd app && xcodegen generate && xcodebuild test -scheme LiveScope -destination 'platform=iOS Simulator,name=iPhone 17'`
- Visual: simulator screenshot of the HUD screen saved under docs/plans/livescope-w1-pipeline.shots/

## Open questions
- On-device latency and fps gates need the owner's iPhone 16 Pro; report them as "needs manual check".
- Model download (~90 MB DINOv2 weights) is allowed once for tests; cache it under ml/.cache.
