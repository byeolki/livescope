# Prior art for the G3 claim

- Date: 2026-11-29. Author: conductor (web search; "not found" means our searches found nothing, not that nothing exists).
- Claim checked: LiveScope runs (a) per-patch vision-SAE features live on a phone camera, (b) Matryoshka coarse-to-fine zoom on the same patch, (c) live feature ablation that changes the classifier's answer next to a matched control.

## Closest prior art

| Work | What it does | Difference from LiveScope |
|-|-|-|
| saev, Stevens et al., "Interpretable and Testable Vision Features via Sparse Autoencoders" (arXiv 2502.06755, v2 2025-11-21), https://arxiv.org/html/2502.06755v2 | Browser demos: suppress one SAE feature and watch the predicted class change; segmentation demo with per-patch feature editing | Dataset images on a server, not a camera, not on-device; no matched control described |
| Prisma / ViT-Prisma (arXiv 2504.19475), https://arxiv.org/abs/2504.19475v3 | 80+ SAEs for CLIP-B and DINO-B; Colab notebooks | No live or camera demo found |
| PatchSAE demo, https://huggingface.co/spaces/dynamical-inference/patchsae-demo | Per-patch SAE activations on precomputed dataset images | Not live, no intervention |
| SAE Explorer (hugofry, 2024-04-29), https://www.lesswrong.com/posts/bCtbuWraqYTDtuARg/towards-multimodal-interpretability-learning-sparse-2 | CLIP ViT-L class-token features with top images | No per-patch view, no camera, no intervention |
| Webcamdinov2, https://1ssb.github.io/webcamdino ; dinov2.cpp, https://github.com/gmh5225/dinov2.cpp | DINOv2 on webcam / edge with PCA features | No SAE; the webcam page says it is not real-time |
| Zaigrajew et al., Matryoshka SAE for CLIP (ICML 2025), https://proceedings.mlr.press/v267/zaigrajew25a.html | Matryoshka SAEs on a vision model | No hosted demo or zoom UI found; LiveScope is not the first Matryoshka vision SAE |
| Nabeshima, "Matryoshka Sparse Autoencoders" (2024-12-14), https://www.lesswrong.com/posts/zbebxYCqsryPALh8C/matryoshka-sparse-autoencoders | Interactive parent/child latent tree viewer | Language model (TinyStories), not live |
| Goodfire "Paint with Ember", https://goodfire.ai/blog/painting-with-concepts | Interactive SAE steering of an image generator | Steers generation, not a classifier on camera input |

## Phrasing for the writeup

"To our knowledge, LiveScope is the first public tool to run a vision-transformer sparse autoencoder live on a phone camera, combining per-patch features, Matryoshka coarse-to-fine zoom on the same patch, and on-device feature ablation that changes the classifier's answer next to a matched control; earlier work does these offline or in the browser on static images (Stevens et al. 2025; Zaigrajew et al. 2025; Nabeshima 2024)."

Do not claim that live ablation, per-patch SAE views or Matryoshka vision SAEs are new on their own. The matched control is stated as a property of LiveScope, not as something others lack.
