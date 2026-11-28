"""SAE checkpoints: `sae.safetensors` (weights + theta + normalisation) and `config.json`."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import torch
from safetensors.torch import load_file, save_file

from livescope_ml.config import SAEConfig, from_json_dict, to_json_dict
from livescope_ml.sae import MatryoshkaBatchTopKSAE

WEIGHTS = "sae.safetensors"
CONFIG = "config.json"
TENSOR_KEYS = ("W_enc", "b_enc", "W_dec", "b_dec", "theta", "norm_mu", "norm_c")


def save_sae(sae: MatryoshkaBatchTopKSAE, directory: Path, extra_config: dict | None = None) -> str:
    """Writes the checkpoint and returns its sae id (first 12 hex digits of the weights file's SHA-256)."""
    directory.mkdir(parents=True, exist_ok=True)
    state = sae.state_dict()
    tensors = {k: state[k].detach().cpu().float().contiguous() for k in TENSOR_KEYS}
    save_file(tensors, directory / WEIGHTS)
    config = {"sae": to_json_dict(sae.config), **(extra_config or {})}
    (directory / CONFIG).write_text(json.dumps(config, indent=1) + "\n")
    return sae_id(directory / WEIGHTS)


def load_sae(directory: Path) -> MatryoshkaBatchTopKSAE:
    config = json.loads((directory / CONFIG).read_text())
    sae = MatryoshkaBatchTopKSAE(from_json_dict(SAEConfig, config["sae"]))
    tensors = load_file(directory / WEIGHTS)
    missing = set(TENSOR_KEYS) - set(tensors)
    if missing:
        raise ValueError(f"{directory / WEIGHTS} lacks {sorted(missing)}")
    sae.load_state_dict({k: tensors[k] for k in TENSOR_KEYS})
    return sae.eval()


def sae_id(weights_path: Path) -> str:
    return hashlib.sha256(weights_path.read_bytes()).hexdigest()[:12]


def fit_normalisation(sae: MatryoshkaBatchTopKSAE, tokens: torch.Tensor) -> None:
    """mu = mean token, c = sqrt(d_in) / mean ||x - mu|| so normalised tokens have mean norm sqrt(d_in)."""
    with torch.no_grad():
        mu = tokens.mean(0)
        c = (tokens.shape[1] ** 0.5) / (tokens - mu).norm(dim=1).mean()
        sae.norm_mu.copy_(mu)
        sae.norm_c.fill_(float(c))
