"""Contract-v1 stub set (design 04 section 5): real graphs and sizes from a seeded random SAE, an 8-feature
catalog padded to d_sae, and a fixture frame with the PyTorch residual rows the app's preprocessing must match."""
from __future__ import annotations

import io
import json
from pathlib import Path

import numpy as np
import torch
from PIL import Image

from livescope_ml.backbone import N_PREFIX, Backbone, grid_side
from livescope_ml.bundle import CatalogHeader, FeatureEntry, write_bundle
from livescope_ml.checkpoint import fit_normalisation, save_sae
from livescope_ml.config import SAEConfig
from livescope_ml.export.coreml import EncoderGraph, ExportInfo, export_models
from livescope_ml.preprocess import app_view, to_tensor01
from livescope_ml.sae import MatryoshkaBatchTopKSAE
from livescope_ml.synthetic import fixture_frame, generated_images, quantize_8bit

STUB_SEED = 20261130
CALIBRATION_SEEDS = (0, 1, 2, 3)
DENSE_FREQUENCY = 0.15
STUB_FEATURES_PER_GROUP = (3, 2, 3)
STUB_THUMB_TIERS = {"shown": 2, "other": 0}
FIXTURE_ROWS = 8
THUMB_SIZE = 80
THUMB_QUALITY = 60


def calibration_images(size: int) -> torch.Tensor:
    return quantize_8bit(torch.cat([generated_images(size, seed) for seed in CALIBRATION_SEEDS]))


def make_stub_sae(backbone: Backbone, config: SAEConfig, images: torch.Tensor) -> MatryoshkaBatchTopKSAE:
    """Seeded random SAE with normalisation fitted on the images and theta set so ~k features per token pass."""
    sae = MatryoshkaBatchTopKSAE(config, seed=STUB_SEED).eval()
    with torch.no_grad():
        tokens = backbone(images)[:, N_PREFIX:].reshape(-1, config.d_in)
        fit_normalisation(sae, tokens)
        a = sae.preactivations(sae.normalize(tokens)).flatten()
        rank = int((1 - config.k / config.d_sae) * a.numel())
        sae.theta.fill_(float(a.kthvalue(rank).values))
    return sae


def gradient_thumbnail(index: int) -> bytes:
    hue = np.linspace(0, 1, THUMB_SIZE)
    angle = index / 16 * 2 * np.pi
    yy, xx = np.meshgrid(hue, hue, indexing="ij")
    t = np.cos(angle) * xx + np.sin(angle) * yy
    rgb = np.stack([t, 1 - t, 0.5 + 0.5 * np.sin(6 * t + index)], -1)
    image = Image.fromarray((rgb.clip(0, 1) * 255).astype(np.uint8), "RGB")
    buffer = io.BytesIO()
    image.save(buffer, "JPEG", quality=THUMB_QUALITY)
    return buffer.getvalue()


def feature_stats(z: torch.Tensor) -> tuple[np.ndarray, np.ndarray]:
    """Per feature: frequency (share of patches active) and scale (99th percentile of active values)."""
    z = z.reshape(-1, z.shape[-1]).numpy()
    active = z > 0
    frequency = active.mean(0)
    scale = np.zeros(z.shape[1], dtype=np.float32)
    for f in np.nonzero(active.any(0))[0]:
        scale[f] = np.percentile(z[active[:, f], f], 99)
    return frequency, scale


def explained_variance(sae: MatryoshkaBatchTopKSAE, x_n: torch.Tensor) -> list[float]:
    z = sae.encode(x_n)
    total = (x_n - x_n.mean(0)).pow(2).sum()
    return [float(1 - (x_n - r).pow(2).sum() / total) for r in sae.decode_prefixes(z)]


def build_catalog_features(config: SAEConfig, frequency: np.ndarray, scale: np.ndarray) -> list[FeatureEntry]:
    """The most frequent non-dense features of each group become the 8 labelled stub features."""
    labelled: set[int] = set()
    for (start, end), count in zip(config.group_ranges, STUB_FEATURES_PER_GROUP):
        candidates = [f for f in np.argsort(-frequency[start:end]) + start if 0 < frequency[f] <= DENSE_FREQUENCY]
        labelled.update(int(f) for f in candidates[:count])
    group_of = np.searchsorted(np.array(config.groups), np.arange(config.d_sae), side="right")
    features, thumb_index = [], 0
    for f in range(config.d_sae):
        entry = FeatureEntry(id=f, group=int(group_of[f]), frequency=float(frequency[f]), scale=float(scale[f]),
                             dense=bool(frequency[f] > DENSE_FREQUENCY))
        if f in labelled:
            entry.label = f"stub feature {f}"
            entry.label_source, entry.label_shown, entry.confidence, entry.consistency = "manual", True, 1.0, 5
            entry.thumbs = [(gradient_thumbnail(thumb_index + i), 0) for i in range(STUB_THUMB_TIERS["shown"])]
            thumb_index += STUB_THUMB_TIERS["shown"]
        features.append(entry)
    return features


def write_fixtures(backbone: Backbone, out_dir: Path) -> None:
    """frame.jpg (1280x720) and the fp32 PyTorch residual rows of 8 patches after centre crop + resize."""
    fixtures = out_dir / "fixtures"
    fixtures.mkdir(parents=True, exist_ok=True)
    fixture_frame().save(fixtures / "frame.jpg", "JPEG", quality=95)
    decoded = Image.open(fixtures / "frame.jpg")
    with torch.no_grad():
        residual = backbone(to_tensor01(app_view(decoded, backbone.input_size)).unsqueeze(0))[0]
    patches = [int(p) for p in np.linspace(0, backbone.n_patches - 1, FIXTURE_ROWS).round()]
    np.save(fixtures / "frame-residual.npy", residual[[N_PREFIX + p for p in patches]].numpy().astype(np.float32))
    (fixtures / "frame.json").write_text(json.dumps({
        "frame": "frame.jpg", "residual": "frame-residual.npy", "inputSize": backbone.input_size,
        "patches": patches, "tokenRows": [N_PREFIX + p for p in patches],
        "preprocess": "centre square crop of the decoded JPEG, then resize to inputSize (PIL Lanczos), RGB",
        "check": "cosine >= 0.99 per row against the encoder residual; a channel swap fails it",
    }, indent=1) + "\n")


def export_stub(classifier: torch.nn.Module, out_dir: Path, input_size: int, layer: int, git: str) -> dict:
    grid_side(input_size)
    config = SAEConfig(layer=layer, input_size=input_size)
    backbone = Backbone(classifier, layer, input_size).eval()
    images = calibration_images(input_size)
    sae = make_stub_sae(backbone, config, images)
    sid = save_sae(sae, out_dir, {"stub": True, "seed": STUB_SEED})
    info = ExportInfo(sae_id=sid, layer=layer, input_size=input_size, groups=config.groups, slots=config.slots, git=git)
    export_models(classifier, sae, info, out_dir)

    with torch.no_grad():
        z = EncoderGraph(backbone, sae)(images)[0]
        x_n = sae.normalize(backbone(images)[:, N_PREFIX:].reshape(-1, config.d_in))
        ev = explained_variance(sae, x_n)
    frequency, scale = feature_stats(z)
    features = build_catalog_features(config, frequency, scale)
    header = CatalogHeader(
        sae_id=sid, d_sae=config.d_sae, groups=config.groups, slots=config.slots, layer=layer, interim=False,
        thumb_tiers=STUB_THUMB_TIERS,
        metrics={"ev": [round(v, 4) for v in ev], "l0": round(float((z > 0).sum(-1).float().mean()), 3),
                 "dead": round(float((frequency == 0).mean()), 4)},
    )
    attributions = [{"imageId": "stub-generated", "author": "LiveScope (generated gradient)", "authorUrl": "",
                     "originalUrl": "", "license": "generated, no third-party content"}]
    sizes = write_bundle(out_dir / "FeatureCatalog", header, features, sae.decoder_raw_space().detach().numpy(), attributions)
    write_fixtures(backbone, out_dir)
    return {"saeId": sid, "catalogBytes": sizes, "labelled": [f.id for f in features if f.label_shown],
            "dead": header.metrics["dead"], "l0": header.metrics["l0"]}
