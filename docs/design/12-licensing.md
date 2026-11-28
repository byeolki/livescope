# 12 Licensing and attribution

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). This list feeds the README credits, the About screen and `attributions.json`. All LiveScope code is written during the hackathon; no code is copied from prior-art repositories (saev, ViT-Prisma, dinov2-coreml), which are cited as related work only.

| Item | Used for | Licence | Obligation | Source |
|-|-|-|-|-|
| DINOv2 code and `dinov2_vits14_reg` weights | backbone (encoder and tail models) | Apache-2.0 | keep licence and notice in README and About; state that the model was converted and truncated | https://github.com/facebookresearch/dinov2 |
| DINOv2 ImageNet linear head (`layers=1`) | causal readout | Apache-2.0 | as above | https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py |
| ImageNet-1k class names | readout labels in `classes.json` | class list only, no images | cite ImageNet | https://www.image-net.org/ |
| COCO 2017 images (train, unlabeled) | SAE training activations only; never redistributed | Flickr licences per image under the COCO terms of use; annotations (unused) CC BY 4.0 | cite COCO in README | https://cocodataset.org/#termsofuse [verify page] |
| Open Images V7 validation images | feature statistics, example crops bundled in the app | CC BY 2.0 as listed per image | per-image attribution (author, original URL, licence) in `attributions.json`, shown on long-press in S4 and linked from README; crops are marked as modified (cropped, resized) | https://storage.googleapis.com/openimages/web/factsfigures_v7.html |
| Open Images annotations | not used | CC BY 4.0 | - | same |
| Qwen3-VL-8B-Instruct (fallback Qwen2.5-VL-7B-Instruct) | offline labelling and scoring; not shipped | Apache-2.0 | cite in README | https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct |
| vLLM | offline inference tool | Apache-2.0 | none for use | https://github.com/vllm-project/vllm |
| PyTorch | ml | BSD-3-Clause | none for use | https://github.com/pytorch/pytorch |
| coremltools | export | BSD-3-Clause | none for use | https://github.com/apple/coremltools |
| Apple SDKs (AVFoundation, Core ML, Metal, SwiftUI) | app | Apple SDK terms | standard | - |
| Owner's own photos | sample photos, demo scenes | owner | none | - |

Not used, by decision: MobileCLIP weights (research-only Apple terms, ADR-008), ImageNet images (ADR-004), SA-1B (research-only licence), LAION.

LiveScope's own licence for the repository: MIT [owner decision; default MIT, on the escalate list as legal text].
