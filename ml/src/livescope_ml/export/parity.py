"""PyTorch fp32 vs Core ML fp16 parity for an exported set, plus Mac latency on each model's contract unit."""
from __future__ import annotations

import time
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
from PIL import Image

from livescope_ml.ablation import causal_batch
from livescope_ml.backbone import N_PREFIX, Backbone, Tail
from livescope_ml.checkpoint import load_sae
from livescope_ml.export.coreml import COMPUTE_UNITS, ENCODER_NAME, TAIL_NAME, TOPK_NAME, EncoderGraph, TopKGraph
from livescope_ml.preprocess import app_view, to_tensor01
from livescope_ml.synthetic import generated_images, quantize_8bit, to_pil

NEAR_TIE_PROB_GAP = 0.02
TOP_N = 10
WARMUP, RUNS = 10, 100


def parity_images(size: int, owner_photos: list[Path]) -> tuple[torch.Tensor, list[str]]:
    """Owner photos (app view) if given, else the 4 generated structured images; always plus 4 noise images."""
    generated = quantize_8bit(generated_images(size, seed=0))
    if owner_photos:
        photos = [to_tensor01(app_view(Image.open(p), size)) for p in owner_photos[:4]]
        names = [p.name for p in owner_photos[:4]]
    else:
        photos = list(generated[:4])
        names = ["gradient", "checker", "rings", "blobs"]
    return torch.stack(photos + list(generated[4:])), names + [f"noise{i}" for i in range(1, 5)]


def top_set(indices: np.ndarray, values: np.ndarray, n: int) -> set[int]:
    order = np.argsort(-values, kind="stable")[:n]
    return {int(indices[j]) for j in order if values[j] > 0}


def global_slot_ids(top: dict, groups: tuple[int, ...]) -> np.ndarray:
    starts = (0, *groups[:-1])
    return np.concatenate([top[f"indices_g{g}"][0].astype(np.int64) + s for g, s in enumerate(starts)], -1)


def _latency(model: ct.models.MLModel, feed: dict) -> dict:
    for _ in range(WARMUP):
        model.predict(feed)
    times = []
    for _ in range(RUNS):
        t = time.perf_counter()
        model.predict(feed)
        times.append((time.perf_counter() - t) * 1000)
    return {"p50_ms": float(np.percentile(times, 50)), "p95_ms": float(np.percentile(times, 95))}


def _pipeline_latency(encoder, topk, feed: dict) -> dict:
    for _ in range(WARMUP):
        topk.predict({"z": encoder.predict(feed)["z"]})
    times = []
    for _ in range(RUNS):
        t = time.perf_counter()
        topk.predict({"z": encoder.predict(feed)["z"]})
        times.append((time.perf_counter() - t) * 1000)
    return {"p50_ms": float(np.percentile(times, 50)), "p95_ms": float(np.percentile(times, 95))}


@torch.no_grad()
def run_parity(set_dir: Path, classifier: torch.nn.Module, owner_photos: list[Path] | None = None,
               measure_latency: bool = True) -> dict:
    sae = load_sae(set_dir)
    cfg = sae.config
    backbone = Backbone(classifier, cfg.layer, cfg.input_size).eval()
    graph = EncoderGraph(backbone, sae).eval()
    topk = TopKGraph(cfg.group_ranges, cfg.slots)
    tail = Tail(classifier, cfg.layer).eval()
    models = {n: ct.models.MLModel(str(set_dir / f"{n}.mlpackage"), compute_units=COMPUTE_UNITS[n])
              for n in (ENCODER_NAME, TOPK_NAME, TAIL_NAME)}
    images, names = parity_images(cfg.input_size, owner_photos or [])
    z_t, _, _, _, residual_t = graph(images)
    decoder = sae.decoder_raw_space().float()
    no_dense = torch.zeros(cfg.d_sae, dtype=torch.bool)

    rows = []
    for i, name in enumerate(names):
        enc = models[ENCODER_NAME].predict({"image": to_pil(images[i])})
        top = models[TOPK_NAME].predict({"z": enc["z"]})
        pc = enc["residual"][0, N_PREFIX:].astype(np.float32)
        pt = residual_t[i, N_PREFIX:].numpy()
        cos = (pc * pt).sum(1) / (np.linalg.norm(pc, axis=1) * np.linalg.norm(pt, axis=1))

        t_vals, *t_idx = (lambda out: (out[-1], *out[:-1]))(topk(z_t[i:i + 1]))
        t_ids = np.concatenate([ix[0].numpy().astype(np.int64) + s for ix, (s, _) in zip(t_idx, cfg.group_ranges)], -1)
        t_vals = t_vals[0].numpy()
        m_ids, m_vals = global_slot_ids(top, cfg.groups), top["values"][0].astype(np.float32)
        overlaps = []
        for p in range(m_ids.shape[0]):
            a, b = top_set(t_ids[p], t_vals[p], TOP_N), top_set(m_ids[p], m_vals[p], TOP_N)
            if a or b:
                overlaps.append(len(a & b) / max(len(a), len(b)))

        batch = causal_batch(residual_t[i], z_t[i], decoder, no_dense, seed=i)
        logits_t = tail(batch.residual)
        logits_m = models[TAIL_NAME].predict({"residual": batch.residual.numpy().astype(np.float16)})["logits"]
        probs = torch.softmax(logits_t, -1)
        top2 = probs.topk(2, -1).values
        agree = (logits_t.argmax(-1).numpy() == logits_m.astype(np.float32).argmax(-1)).tolist()
        near_tie = ((top2[:, 0] - top2[:, 1]) < NEAR_TIE_PROB_GAP).tolist()
        logit_cos = [float(np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b)))
                     for a, b in zip(logits_t.numpy(), logits_m.astype(np.float32))]
        rows.append({
            "image": name, "patch_cos_mean": float(cos.mean()), "patch_cos_min": float(cos.min()),
            "top10_overlap_mean": float(np.mean(overlaps)) if overlaps else 1.0,
            "tail_top1_agree": agree, "tail_near_tie": near_tie, "tail_logit_cos": logit_cos,
            "ablated_feature": batch.feature, "control": batch.control,
        })

    unexplained = [(r["image"], j) for r in rows for j, (a, t) in enumerate(zip(r["tail_top1_agree"], r["tail_near_tie"]))
                   if not a and not t]
    summary = {
        "set": str(set_dir), "images": names,
        "patch_cos_mean": float(np.mean([r["patch_cos_mean"] for r in rows])),
        "patch_cos_min": float(min(r["patch_cos_min"] for r in rows)),
        "top10_overlap_mean": float(np.mean([r["top10_overlap_mean"] for r in rows])),
        "tail_rows_agree": sum(sum(r["tail_top1_agree"]) for r in rows), "tail_rows": 3 * len(rows),
        "tail_disagreements_not_near_tie": unexplained,
        "rows": rows,
    }
    summary["compute_plan"] = compute_plan_summary(set_dir)
    if measure_latency:
        enc_feed = {"image": to_pil(images[0])}
        z = models[ENCODER_NAME].predict(enc_feed)["z"]
        summary["latency_mac"] = {
            "encoder": _latency(models[ENCODER_NAME], enc_feed),
            "topk": _latency(models[TOPK_NAME], {"z": z}),
            "encoder_plus_topk": _pipeline_latency(models[ENCODER_NAME], models[TOPK_NAME], enc_feed),
            "tail_batch3": _latency(models[TAIL_NAME], {"residual": batch.residual.numpy().astype(np.float16)}),
            "note": "Python predict() on this Mac; contract compute units; 10 warmup + 100 runs",
        }
    return summary


def compute_plan_summary(set_dir: Path) -> dict:
    from livescope_ml.export.compute_plan import ane_preferred_share, int_concat_ops, op_placements

    out = {}
    for name in (ENCODER_NAME, TOPK_NAME, TAIL_NAME):
        placements = op_placements(set_dir / f"{name}.mlpackage", COMPUTE_UNITS[name])
        out[name] = {"ops": len(placements), "ane_preferred_share": ane_preferred_share(placements),
                     "gpu_ops": sum(p.preferred == "GPU" for p in placements),
                     "int_concat_ops": int_concat_ops(set_dir / f"{name}.mlpackage")}
    return out


def parity_passes(summary: dict) -> list[str]:
    """Gate failures (empty = pass): cosine >= 0.99 mean, top-10 overlap >= 0.8, tail rows agree except near-ties."""
    failures = []
    if summary["patch_cos_mean"] < 0.99:
        failures.append(f"patch cosine mean {summary['patch_cos_mean']:.4f} < 0.99")
    if summary["top10_overlap_mean"] < 0.8:
        failures.append(f"top-10 overlap {summary['top10_overlap_mean']:.3f} < 0.8")
    if summary["tail_disagreements_not_near_tie"]:
        failures.append(f"tail top-1 disagreements: {summary['tail_disagreements_not_near_tie']}")
    plan = summary.get("compute_plan", {})
    if plan:
        if plan[ENCODER_NAME]["ane_preferred_share"] < 0.95:
            failures.append(f"encoder ANE share {plan[ENCODER_NAME]['ane_preferred_share']:.3f} < 0.95")
        if plan[TOPK_NAME]["gpu_ops"]:
            failures.append("top-k model has GPU ops")
        if any(v["int_concat_ops"] for v in plan.values()):
            failures.append("an exported graph concatenates integer tensors")
    return failures
