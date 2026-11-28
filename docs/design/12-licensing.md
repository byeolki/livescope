# 12 Licensing and attribution

Part of the LiveScope design (index: [livescope-design.md](livescope-design.md)). This list feeds the README credits, the About screen and `attributions.json`. All LiveScope code is written during the hackathon, starting with the first commit on 2026-11-28; no code is copied from prior-art repositories (saev, ViT-Prisma, dinov2-coreml), which are cited as related work only. The official rules require the README to attribute datasets and pretrained weights (ADR-021).

| Item | Used for | Licence | Obligation | Source |
|-|-|-|-|-|
| DINOv2 code and `dinov2_vits14_reg` weights (`dinov2_vits14_reg4_pretrain.pth`) | backbone (encoder and tail models) | Apache-2.0: "DINOv2 code and model weights are released under the Apache License 2.0" | keep the licence text and any NOTICE in README and About; state that the model was converted to Core ML and split at block 10 (a modified work). The same repository also hosts XRay-DINO and Cell-DINO under non-commercial terms; the Apache grant covers DINOv2 only, and we use nothing else. | https://github.com/facebookresearch/dinov2 |
| DINOv2 ImageNet linear head, `layers=1` (`dinov2_vits14_reg4_linear_head.pth`, 3.1 MB, a separate download) | causal readout | Apache-2.0 | as above; `dinov2_vits14_reg_lc` defaults to `layers=4`, so `layers=1` is passed explicitly (strict state-dict loading fails loudly otherwise) | https://raw.githubusercontent.com/facebookresearch/dinov2/main/dinov2/hub/classifiers.py |
| ImageNet-1k class names (1000 strings) | readout labels in `classes.json` | the strings are WordNet synset lemmas; WordNet's licence is permissive; no ImageNet image is downloaded or redistributed | cite ImageNet (Deng et al., 2009) and WordNet (Princeton University) in README; re-read ImageNet's terms page on the owner's network before the README freeze [verify: image-net.org was unreachable from the review machine] | https://www.image-net.org/ , https://wordnet.princeton.edu/license-and-commercial-use |
| COCO 2017 images (train, unlabeled) | SAE training activations only; never redistributed, shown or committed | COCO terms: "The COCO Consortium does not own the copyright of the images. Use of the images must abide by the Flickr Terms of Use." Annotations (unused) CC BY 4.0. | cite COCO (Lin et al., 2014) in README; state that no COCO image is redistributed | https://cocodataset.org/dataset/termsofuse.htm |
| Open Images V7 validation images | feature statistics, example crops bundled in the app | listed as CC BY 2.0 per image; Google: "we make no representations or warranties regarding the license status of each image and you should verify the license for each image yourself" | per-image attribution (author, original URL, licence) in `attributions.json`, a photo-credits list in About and the README; crops marked as modified (cropped, resized); Google's no-warranty sentence in README and About | https://storage.googleapis.com/openimages/web/factsfigures_v7.html |
| Open Images annotations | not used | CC BY 4.0 | - | same |
| Qwen3-VL-8B-Instruct (8.77B parameters; fallback Qwen2.5-VL-7B-Instruct) | offline labelling and scoring; not shipped | Apache-2.0 | cite in README | https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct |
| vLLM | offline inference tool | Apache-2.0 | none for use | https://github.com/vllm-project/vllm |
| PyTorch | ml | BSD-3-Clause | none for use | https://github.com/pytorch/pytorch |
| coremltools | export | BSD-3-Clause | none for use | https://github.com/apple/coremltools |
| Apple SDKs (AVFoundation, Core ML, Metal, SwiftUI) | app | Apple SDK terms | standard | - |
| Owner's own photos | sample photos, demo scenes, fixtures, the RISK-11 crop fallback, `docs/gallery/` | owner | none | - |

Not used, by decision: MobileCLIP weights (research-only Apple terms, ADR-008), ImageNet images (ADR-004), COCO images as crops (no per-image licence field, ADR-035), SA-1B (research-only licence), LAION.

LiveScope's own licence for the repository: MIT [open question 4 in [09-schedule.md](09-schedule.md); legal text, so it waits for the owner's yes].
