"""First-minutes probe on the rental: exact CUDA BatchTopK cost and truncated-backbone images/s (bf16).
Usage: uv run --no-sync python scripts/probe_cuda.py"""
import json
import time

import torch

from livescope_ml.backbone import Backbone, load_classifier


def timed(fn, n=20):
    fn()
    torch.cuda.synchronize()
    t = time.perf_counter()
    for _ in range(n):
        fn()
    torch.cuda.synchronize()
    return (time.perf_counter() - t) / n * 1000


def main():
    device = torch.device("cuda")
    out = {"gpu": torch.cuda.get_device_name(0), "cuda": torch.version.cuda, "torch": torch.__version__}
    for batch in (4096, 8192):
        a = torch.relu(torch.randn(batch, 8192, device=device))
        out[f"batch_topk_ms_b{batch}"] = timed(lambda: a.flatten().topk(32 * batch, sorted=False))
        w = torch.randn(384, 8192, device=device)
        x = torch.randn(batch, 384, device=device)
        out[f"encoder_matmul_ms_b{batch}"] = timed(lambda: x @ w)
    backbone = Backbone(load_classifier(), 11).to(device).eval()
    images = torch.rand(256, 3, 224, 224, device=device)
    with torch.no_grad(), torch.autocast("cuda", dtype=torch.bfloat16):
        ms = timed(lambda: backbone.forward_layers(images, (10, 11)), n=10)
    out["backbone_l11_images_per_s_bf16_b256"] = 256 / (ms / 1000)
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
