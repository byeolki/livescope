# LiveScope design (v0.1, 2026-11-28)

Real-time, on-device vision SAE microscope for iPhone. Point the camera at anything; see which interpretable features a vision transformer activates, patch by patch, live.

## Decisions (tentative, from independent review 11/28)
- Backbone: DINOv2-S/14 with registers, 224 input (try 308), read layer 9-11. Reason: best patch-level features; Apple ships a Core ML DINOv2-S based model (Depth Anything V2 Small, 26-34 ms on iPhone 15/16 Pro at 518x392). Rejected: MobileCLIP/FastViT (hybrid conv, no uniform patch tokens), CLIP B/16 (noisy patch maps), SigLIP (too heavy).
- SAE: Matryoshka BatchTopK, 384 -> 8192 (groups 512/2048/8192), k=32. Trained by us on a vast.ai RTX 5090 (streamed activations, ImageNet train, 64 patches/image). Public SAEs (Prisma, saev) only as baseline/fallback.
- Fused Core ML package: backbone + SAE encoder, top-k indices/values computed in-model (raw 256x8k fp16 output is too large per frame).
- Labels: VLM (Qwen2.5-VL-7B via vLLM) captions of top-activating crops, cross-scored with MobileCLIP; low-confidence labels hidden; hand-check 30 demo features.
- Example crops from COCO (licensing), not ImageNet.
- Stability: EMA on activations + hysteresis for top features.
- Differentiator demo: Matryoshka "zoom" (coarse -> fine features) and a causal demo (ablate a feature, watch a downstream readout change live).
- Same Swift core also builds a macOS webcam target for judges who cannot install the iPhone app.

## Week-1 pass/fail gates
- Fused model p50 latency <= 25 ms on the owner iPhone 16 Pro (A18 Pro) and full camera loop >= 20 fps (fallback below 15 fps: lower resolution or fewer features).
- Core ML fp16 vs PyTorch: patch cosine >= 0.99, top-10 feature overlap >= 80%.
- SAE: explained variance >= 75%, dead features < 10%, training <= 8 h.
- 50 random features hand-checked: >= 60% meaningful. VLM label accuracy >= 60%.
- Static scene: consecutive-frame top-5 Jaccard >= 0.6.

## Cut order if late
Multiple backbones, layer switching, on-device text search, steering.

## Schedule
- 11/29-12/5: pipeline + gates
- 12/6-12/12: overlay, tap inspector, feature browser, label search
- 12/13-12/17: EMA, causal demo, Mac target, polish
- 12/18-12/20: video, writeup, buffer. Submit by 12/21 14:00 KST.

## Sources
- https://huggingface.co/apple/coreml-depth-anything-v2-small
- https://github.com/apple/ml-mobileclip
- https://github.com/OSU-NLP-Group/saev
- https://github.com/Prisma-Multimodal/ViT-Prisma
- https://github.com/VimalMollyn/dinov2-coreml
