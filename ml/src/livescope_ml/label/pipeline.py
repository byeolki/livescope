"""R2 labelling run on the rental: eligible features, review crops, the GPU pass for outlines and the easy-negative
pool, label grids and requests, VLM labels, scoring grids and confidence. Writes everything under one folder."""
from __future__ import annotations

import json
import time
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import pyarrow.parquet as pq
import torch
from PIL import Image
from torch.utils.data import DataLoader

from livescope_ml.backbone import N_PREFIX, Backbone, grid_side
from livescope_ml.crops import review_crop
from livescope_ml.data.openimages import open_upright
from livescope_ml.label.grids import full_image_grid, label_grid, outline_mask, scoring_grid
from livescope_ml.label.score import (MIN_EXAMPLE_IMAGES, CropRef, balanced_accuracy, build_trials,
                                      confidence, easy_sampler_from_pool)
from livescope_ml.label.vlm import (LABEL_MAX_TOKENS, SCORE_MAX_TOKENS, SCORE_PROMPT, VLM, Request,
                                    generate_with_retry, label_prompt, parse_label, parse_matches)
from livescope_ml.preprocess import app_view
from livescope_ml.sae import MatryoshkaBatchTopKSAE
from livescope_ml.seeding import derive_seed
from livescope_ml.stats import AppViewDataset, ExampleImage

DENSE_FREQUENCY = 0.15
CROPS_NEEDED = 28
FULL_IMAGES = 4
POOL_IMAGES = 2000
FULL_IMAGE_GROUPS = (0, 1)


@dataclass(frozen=True)
class ImageSource:
    path: Path
    rotation: float


def eligible_features(stats_dir: Path) -> tuple[list[int], np.ndarray]:
    """Not dead, not dense, at least 28 distinct example images (12 for labelling + 16 held out)."""
    table = pq.read_table(stats_dir / "stats.parquet").to_pydict()
    images, frequency = np.asarray(table["images"]), np.asarray(table["frequency"])
    ok = (images >= MIN_EXAMPLE_IMAGES) & (frequency > 0) & (frequency <= DENSE_FREQUENCY)
    return [int(f) for f in np.nonzero(ok)[0]], np.asarray(table["group"])


def crop_path(out: Path, feature: int, rank: int) -> Path:
    return out / "crops" / f"{feature:05d}" / f"{rank:02d}.jpg"


def _render_image_jobs(args) -> int:
    source, jobs, grid, out = args
    image = open_upright(source.path, source.rotation)
    for feature, rank, patch in jobs:
        path = crop_path(out, feature, rank)
        path.parent.mkdir(parents=True, exist_ok=True)
        review_crop(image, patch, grid).save(path, "JPEG", quality=90)
    return len(jobs)


def render_crops(examples: dict, features: set[int], sources: dict[str, ImageSource], grid: int, out: Path,
                 workers: int) -> int:
    """128 px crops with the red box for ranks 1-28 of every eligible feature, one decode per image."""
    jobs = defaultdict(list)
    for f, rank, image_id, patch in zip(examples["feature"], examples["rank"], examples["image_id"], examples["patch"]):
        if f in features and rank < CROPS_NEEDED and not crop_path(out, f, rank).exists():
            jobs[image_id].append((int(f), int(rank), int(patch)))
    tasks = [(sources[i], j, grid, out) for i, j in jobs.items() if i in sources]
    if workers <= 1:
        return sum(map(_render_image_jobs, tasks))
    with ProcessPoolExecutor(workers) as pool:
        return sum(pool.map(_render_image_jobs, tasks, chunksize=16))


@torch.no_grad()
def gpu_pass(backbone: Backbone, sae: MatryoshkaBatchTopKSAE, images: list[ExampleImage],
             outline_pairs: dict[str, list[int]], pool_ids: set[str], device: torch.device,
             batch_size: int = 64, workers: int = 16):
    """Per image: active-feature sets per patch (pool images) and active-patch masks (outline features)."""
    backbone, sae = backbone.to(device).eval(), sae.to(device).eval()
    n = grid_side(backbone.input_size)
    active_sets: dict[str, list[set[int]]] = {}
    masks: dict[tuple[int, str], np.ndarray] = {}
    loader = DataLoader(AppViewDataset(images, backbone.input_size), batch_size=batch_size,
                        num_workers=workers if workers > 1 else 0)
    for views, index in loader:
        with torch.autocast(device.type, dtype=torch.bfloat16, enabled=device.type == "cuda"):
            residual = backbone(views.to(device))
        z = sae.encode(sae.normalize(residual[:, N_PREFIX:].float()))
        for b in range(views.shape[0]):
            image_id = images[int(index[b])].image_id
            zb = z[b]
            if image_id in pool_ids:
                nz = (zb > 0).nonzero().cpu().numpy()
                sets = [set() for _ in range(zb.shape[0])]
                for p, f in nz:
                    sets[p].add(int(f))
                active_sets[image_id] = sets
            for f in outline_pairs.get(image_id, []):
                masks[(f, image_id)] = (zb[:, f] > 0).cpu().numpy().reshape(n, n)
    return active_sets, masks


def write_label_inputs(features: list[int], groups_of: np.ndarray, examples: dict, sources: dict[str, ImageSource],
                       masks: dict, input_size: int, out: Path) -> list[Request]:
    by_feature = defaultdict(dict)
    for f, rank, image_id in zip(examples["feature"], examples["rank"], examples["image_id"]):
        if rank < FULL_IMAGES:
            by_feature[int(f)][int(rank)] = image_id
    requests = []
    grids = out / "grids"
    grids.mkdir(parents=True, exist_ok=True)
    for f in features:
        crops = [Image.open(crop_path(out, f, r)) for r in range(12)]
        label_path = grids / f"label-{f:05d}.jpg"
        label_grid(crops).save(label_path, "JPEG", quality=90)
        images = [str(label_path)]
        with_full = int(groups_of[f]) in FULL_IMAGE_GROUPS
        if with_full:
            outlined = []
            for r in range(FULL_IMAGES):
                image_id = by_feature[f][r]
                view = app_view(open_upright(sources[image_id].path, sources[image_id].rotation), input_size)
                outlined.append(outline_mask(view, masks[(f, image_id)]))
            full_path = grids / f"full-{f:05d}.jpg"
            full_image_grid(outlined).save(full_path, "JPEG", quality=90)
            images.append(str(full_path))
        requests.append(Request(f"label-{f}", tuple(images), label_prompt(with_full), LABEL_MAX_TOKENS))
    return requests


def relabel_marker_features(vlm: VLM, groups_of: np.ndarray, out: Path) -> dict:
    """Second pass for features whose label describes the red marker: same grids, prompt + marker note.
    Updates labels.json in place (`relabelled: true`) and returns the pass summary."""
    from livescope_ml.label.vlm import describes_marker

    data = json.loads((out / "labels.json").read_text())
    flagged = [int(f) for f, v in data["labels"].items() if v["label"] and describes_marker(v["label"])]
    requests = []
    for f in flagged:
        images = [str(out / "grids" / f"label-{f:05d}.jpg")]
        full = out / "grids" / f"full-{f:05d}.jpg"
        if full.exists():
            images.append(str(full))
        requests.append(Request(f"label-{f}", tuple(images), label_prompt(full.exists(), marker_note=True),
                                LABEL_MAX_TOKENS))
    started = time.perf_counter()
    result = generate_with_retry(vlm, requests, parse_label) if requests else None
    still_marker = 0
    for req in requests:
        f = req.id.split("-")[1]
        parsed = result.parsed.get(req.id)
        if parsed and not describes_marker(parsed[0]):
            data["labels"][f] = {"label": parsed[0], "consistency": parsed[1], "relabelled": True}
        else:
            still_marker += 1
            data["labels"][f] = {"label": "", "consistency": None, "relabelled": True}
    summary = {"flagged": len(flagged), "still_marker_or_failed": still_marker,
               "seconds": time.perf_counter() - started}
    data["relabel_summary"] = summary
    (out / "labels.json").write_text(json.dumps(data, indent=1) + "\n")
    return {"summary": summary, "features": flagged}


def run_labels(vlm: VLM, requests: list[Request], out: Path) -> dict:
    started = time.perf_counter()
    result = generate_with_retry(vlm, requests, parse_label)
    seconds = time.perf_counter() - started
    labels = {}
    for req in requests:
        f = int(req.id.split("-")[1])
        parsed = result.parsed.get(req.id)
        labels[f] = {"label": parsed[0], "consistency": parsed[1]} if parsed else {"label": "", "consistency": None}
    summary = {"requests": len(requests), "retried": result.retried, "failed": len(result.failed),
               "seconds": seconds, "req_per_s": len(requests) / max(seconds, 1e-9)}
    (out / "labels.json").write_text(json.dumps({"summary": summary, "labels": labels}, indent=1) + "\n")
    (out / "labels-raw.json").write_text(json.dumps(result.raw) + "\n")
    return summary


def _crop_for(ref: CropRef, out: Path, pool_crops: dict) -> Image.Image:
    if ref.kind == "top":
        return Image.open(crop_path(out, ref.feature, ref.rank))
    return pool_crops[(ref.image_id, ref.patch)]


def run_scores(vlm: VLM, features: list[int], groups_of: np.ndarray, labels: dict, active_sets: dict,
               sources: dict[str, ImageSource], grid: int, out: Path, seed: int = 0,
               only: set[int] | None = None) -> dict:
    """Two scoring trials per labelled feature; writes confidence into scores.json. With `only`, scores just
    those features and merges them into an existing scores.json."""
    labelled = [f for f in features if labels[f]["label"] and (only is None or f in only)]
    by_group = defaultdict(list)
    for f in features:
        by_group[int(groups_of[f])].append(f)
    sampler = easy_sampler_from_pool(active_sets)
    trials, unscored = {}, []
    for f in labelled:
        try:
            trials[f] = build_trials(f, by_group[int(groups_of[f])], sampler, seed)
        except (ValueError, RuntimeError):
            unscored.append(f)  # too few same-group features or inactive pool patches: no confidence

    needed = defaultdict(set)
    for ts in trials.values():
        for t in ts:
            for c in t.cells:
                if c.kind == "patch":
                    needed[c.image_id].add(c.patch)
    pool_crops = {}
    for image_id, patches in needed.items():
        image = open_upright(sources[image_id].path, sources[image_id].rotation)
        for p in patches:
            pool_crops[(image_id, p)] = review_crop(image, p, grid)

    grids = out / "score-grids"
    grids.mkdir(parents=True, exist_ok=True)
    requests, truth = [], {}
    for f, ts in trials.items():
        for t in ts:
            path = grids / f"score-{f:05d}-{t.index}.jpg"
            scoring_grid([_crop_for(c, out, pool_crops) for c in t.cells]).save(path, "JPEG", quality=90)
            rid = f"score-{f}-{t.index}"
            requests.append(Request(rid, (str(path),), SCORE_PROMPT.format(label=labels[f]["label"]), SCORE_MAX_TOKENS))
            truth[rid] = t.is_positive
    started = time.perf_counter()
    result = generate_with_retry(vlm, requests, parse_matches)
    seconds = time.perf_counter() - started
    scores = {}
    for f, ts in trials.items():
        per_trial = []
        for t in ts:
            rid = f"score-{f}-{t.index}"
            matches = result.parsed.get(rid)
            per_trial.append(balanced_accuracy(matches, truth[rid]) if matches is not None else None)
        scores[f] = {"trials": per_trial, "confidence": confidence(per_trial)}
    for f in unscored:
        scores[f] = {"trials": [], "confidence": None}
    if only is not None:
        previous = json.loads((out / "scores.json").read_text())
        merged = {int(k): v for k, v in previous["scores"].items()}
        for f in only:
            merged[f] = scores.get(f, {"trials": [], "confidence": None})
        scores = merged
    summary = {"features": len(trials), "unscored": len(unscored), "requests": len(requests), "retried": result.retried,
               "failed": len(result.failed), "seconds": seconds, "req_per_s": len(requests) / max(seconds, 1e-9)}
    name = "scores" if only is None else "scores-relabel"
    if only is not None:
        summary = {"pass": "relabel", **summary, "first_pass": previous["summary"]}
    (out / "scores.json").write_text(json.dumps({"summary": summary, "scores": scores}, indent=1) + "\n")
    (out / f"{name}-raw.json").write_text(json.dumps(result.raw) + "\n")
    return summary


def pool_image_ids(image_ids: list[str], seed: int = 0, n: int = POOL_IMAGES) -> list[str]:
    return sorted(image_ids, key=lambda i: derive_seed("easy-negative-pool", seed, i))[:n]
