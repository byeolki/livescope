"""Contract-v1 Core ML export (design 04): LiveScopeEncoder, LiveScopeTopK and LiveScopeTail.

Graph rules from spike A: never concatenate integer tensors in a graph (pushes the whole model off the ANE),
never carry feature ids in fp16, keep top-k out of the encoder.
"""
from __future__ import annotations

import warnings
from dataclasses import dataclass
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
import torch.nn as nn

from livescope_ml.backbone import BACKBONE_ID, D_MODEL, N_PREFIX, Backbone, Tail, grid_side
from livescope_ml.config import CONTRACT_VERSION
from livescope_ml.sae import MatryoshkaBatchTopKSAE

ENCODER_NAME = "LiveScopeEncoder"
TOPK_NAME = "LiveScopeTopK"
TAIL_NAME = "LiveScopeTail"
TAIL_BATCH = 3
DEPLOYMENT_TARGET = ct.target.iOS17
COMPUTE_UNITS = {
    ENCODER_NAME: ct.ComputeUnit.CPU_AND_NE,
    TOPK_NAME: ct.ComputeUnit.CPU_ONLY,
    TAIL_NAME: ct.ComputeUnit.CPU_AND_NE,
}


class EncoderGraph(nn.Module):
    """Backbone to the read layer fused with the SAE encoder; normalisation folded into W_enc and b_enc.

    a = ReLU((c (x - mu) - b_dec) W_enc + b_enc) = ReLU(x (c W_enc) + b_enc - (c mu + b_dec) W_enc)
    """

    def __init__(self, backbone: Backbone, sae: MatryoshkaBatchTopKSAE):
        super().__init__()
        self.backbone = backbone
        with torch.no_grad():
            c = sae.norm_c.float()
            w = sae.W_enc.float()
            self.register_buffer("w_enc", (c * w).clone())
            self.register_buffer("b_enc", (sae.b_enc.float() - (c * sae.norm_mu.float() + sae.b_dec.float()) @ w).clone())
            self.register_buffer("theta", sae.theta.float().clone())

    def forward(self, images01: torch.Tensor):
        residual = self.backbone(images01)
        a = torch.relu(residual[:, N_PREFIX:] @ self.w_enc + self.b_enc)
        z = a * (a > self.theta).to(a.dtype)
        active = (z > 0).to(z.dtype)
        return z, z.max(dim=1).values, z.sum(dim=1), active.sum(dim=1), residual


class TopKGraph(nn.Module):
    """Per-group top-k; group-local int32 indices stay separate tensors, values are concatenated (float)."""

    def __init__(self, group_ranges: list[tuple[int, int]], slots: tuple[int, ...]):
        super().__init__()
        self.group_ranges = group_ranges
        self.slots = slots

    def forward(self, z: torch.Tensor):
        values, indices = [], []
        for (start, end), k in zip(self.group_ranges, self.slots):
            v, i = torch.topk(z[..., start:end], k, dim=-1)
            values.append(v)
            indices.append(i.to(torch.int32))
        return (*indices, torch.cat(values, dim=-1))


@dataclass(frozen=True)
class ExportInfo:
    sae_id: str
    layer: int
    input_size: int
    groups: tuple[int, ...]
    slots: tuple[int, ...]
    git: str

    def metadata(self, role: str) -> dict[str, str]:
        return {
            "livescope.contract": str(CONTRACT_VERSION),
            "livescope.role": role,
            "livescope.sae_id": self.sae_id,
            "livescope.backbone": BACKBONE_ID,
            "livescope.layer": str(self.layer),
            "livescope.input_size": str(self.input_size),
            "livescope.groups": ",".join(map(str, self.groups)),
            "livescope.slots": ",".join(map(str, self.slots)),
            "livescope.git": self.git,
        }


def _convert(module: nn.Module, example: torch.Tensor, inputs: list, outputs: list) -> ct.models.MLModel:
    with torch.no_grad():
        traced = torch.jit.trace(module.eval(), example)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return ct.convert(
            traced,
            inputs=inputs,
            outputs=outputs,
            convert_to="mlprogram",
            compute_precision=ct.precision.FLOAT16,
            minimum_deployment_target=DEPLOYMENT_TARGET,
        )


def _finish(model: ct.models.MLModel, info: ExportInfo, role: str, description: str, path: Path) -> Path:
    model.user_defined_metadata.update(info.metadata(role))
    model.short_description = description
    model.author = "LiveScope"
    model.save(str(path))
    return path


def export_encoder(backbone: Backbone, sae: MatryoshkaBatchTopKSAE, info: ExportInfo, out_dir: Path) -> Path:
    size = info.input_size
    model = _convert(
        EncoderGraph(backbone, sae),
        torch.rand(1, 3, size, size),
        [ct.ImageType(name="image", shape=(1, 3, size, size), scale=1 / 255.0, color_layout=ct.colorlayout.RGB)],
        [ct.TensorType(name=n, dtype=np.float16) for n in ("z", "featureMax", "featureSum", "featureCount", "residual")],
    )
    return _finish(model, info, "encoder", "DINOv2-S/14-reg to the read layer + SAE encoder", out_dir / f"{ENCODER_NAME}.mlpackage")


def export_topk(info: ExportInfo, d_sae: int, out_dir: Path) -> Path:
    n = grid_side(info.input_size) ** 2
    starts = (0, *info.groups[:-1])
    group_ranges = list(zip(starts, info.groups))
    model = _convert(
        TopKGraph(group_ranges, info.slots),
        torch.rand(1, n, d_sae),
        [ct.TensorType(name="z", shape=(1, n, d_sae), dtype=np.float16)],
        [ct.TensorType(name=f"indices_g{g}", dtype=np.int32) for g in range(len(info.groups))]
        + [ct.TensorType(name="values", dtype=np.float16)],
    )
    return _finish(model, info, "topk", "Per-group top-k of SAE activations (group-local ids)", out_dir / f"{TOPK_NAME}.mlpackage")


def export_tail(tail: Tail, info: ExportInfo, out_dir: Path) -> Path:
    tokens = N_PREFIX + grid_side(info.input_size) ** 2
    model = _convert(
        tail,
        torch.randn(TAIL_BATCH, tokens, D_MODEL),
        [ct.TensorType(name="residual", shape=(TAIL_BATCH, tokens, D_MODEL), dtype=np.float16)],
        [ct.TensorType(name="logits", dtype=np.float16)],
    )
    return _finish(model, info, "tail", "Blocks after the read layer + DINOv2 ImageNet linear head", out_dir / f"{TAIL_NAME}.mlpackage")


def export_models(classifier: nn.Module, sae: MatryoshkaBatchTopKSAE, info: ExportInfo, out_dir: Path) -> list[Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    backbone = Backbone(classifier, info.layer, info.input_size).eval()
    return [
        export_encoder(backbone, sae, info, out_dir),
        export_topk(info, sae.config.d_sae, out_dir),
        export_tail(Tail(classifier, info.layer).eval(), info, out_dir),
    ]


def update_contract(set_dir: Path, git: str) -> dict:
    """Moves an exported set to the current contract without touching the encoder or tail graphs or weights:
    rewrites the slot counts in config.json (sae_id hashes only sae.safetensors, so it is unchanged),
    re-exports LiveScopeTopK, and rewrites only the contract and slot metadata of the encoder and tail."""
    import json
    import shutil

    from livescope_ml.checkpoint import CONFIG, WEIGHTS, load_sae, sae_id
    from livescope_ml.config import CONTRACT_SLOTS

    config_path = set_dir / CONFIG
    config = json.loads(config_path.read_text())
    previous_slots = tuple(config["sae"]["slots"])
    config["sae"]["slots"] = list(CONTRACT_SLOTS)
    config_path.write_text(json.dumps(config, indent=1) + "\n")
    sae = load_sae(set_dir)
    c = sae.config
    info = ExportInfo(sae_id=sae_id(set_dir / WEIGHTS), layer=c.layer, input_size=c.input_size, groups=c.groups,
                      slots=c.slots, git=git)
    topk_path = set_dir / f"{TOPK_NAME}.mlpackage"
    shutil.rmtree(topk_path, ignore_errors=True)
    export_topk(info, c.d_sae, set_dir)
    for name in (ENCODER_NAME, TAIL_NAME):
        path = set_dir / f"{name}.mlpackage"
        model = ct.models.MLModel(str(path), skip_model_load=True)
        if model.user_defined_metadata["livescope.sae_id"] != info.sae_id:
            raise ValueError(f"{name} belongs to SAE {model.user_defined_metadata['livescope.sae_id']}, not {info.sae_id}")
        model.user_defined_metadata["livescope.contract"] = str(CONTRACT_VERSION)
        model.user_defined_metadata["livescope.slots"] = ",".join(map(str, c.slots))
        staged = set_dir / f"{name}.contract-update.mlpackage"
        shutil.rmtree(staged, ignore_errors=True)
        model.save(str(staged))
        shutil.rmtree(path)
        staged.rename(path)
    return {"saeId": info.sae_id, "slots": list(c.slots), "previous_slots": list(previous_slots)}
