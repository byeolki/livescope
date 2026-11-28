"""SAE training loop (design 03 section 5): Matryoshka + aux-k losses, warmup/decay schedule, clipping,
dead tracking, theta estimate, metrics.jsonl and model-only checkpoints (no resume)."""
from __future__ import annotations

import json
import shutil
import time
from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path

import torch

from livescope_ml.checkpoint import save_sae
from livescope_ml.config import TrainConfig, to_json_dict
from livescope_ml.sae import MatryoshkaBatchTopKSAE, ThresholdEstimator


def lr_at(step: int, config: TrainConfig) -> float:
    """Linear warmup, constant, then linear decay to 0 over the last `decay_fraction` of steps."""
    total = config.steps
    if step < config.warmup_steps:
        return config.lr * (step + 1) / config.warmup_steps
    decay_start = int(total * (1 - config.decay_fraction))
    if step >= decay_start and total > decay_start:
        return config.lr * max(0.0, (total - step) / (total - decay_start))
    return config.lr


def normalised_mse(x: torch.Tensor, recon: torch.Tensor) -> torch.Tensor:
    return (x - recon).pow(2).sum() / (x - x.mean(0)).pow(2).sum()


@dataclass
class StepResult:
    loss: torch.Tensor
    nmse: list[float]
    aux: float
    z: torch.Tensor


class DeadTracker:
    """Tokens since each feature last fired; dead = not fired within `window` tokens."""

    def __init__(self, d_sae: int, window: int, device: torch.device):
        self.since = torch.zeros(d_sae, dtype=torch.long, device=device)
        self.window = window

    def update(self, z: torch.Tensor) -> None:
        self.since += z.shape[0]
        self.since[(z > 0).any(0)] = 0

    def dead_mask(self, window: int | None = None) -> torch.Tensor:
        return self.since >= (self.window if window is None else window)


def matryoshka_step(sae: MatryoshkaBatchTopKSAE, x_n: torch.Tensor, dead: torch.Tensor, aux_coef: float) -> StepResult:
    a, z = sae.encode_train(x_n)
    recons = sae.decode_prefixes(z)
    terms = [normalised_mse(x_n, r) for r in recons]
    loss = torch.stack(terms).mean()
    aux_value = 0.0
    dead_idx = dead.nonzero().squeeze(1)
    if dead_idx.numel():
        residual = (x_n - recons[-1]).detach()
        dead_pre = a[:, dead_idx]
        k = min(sae.config.k_aux, dead_idx.numel())
        values, local = dead_pre.topk(k, dim=-1)
        aux_z = torch.zeros_like(dead_pre).scatter(-1, local, values)
        aux_recon = aux_z @ sae.W_dec[dead_idx]  # no b_dec: the aux code models the residual
        aux = (residual - aux_recon).pow(2).sum() / residual.pow(2).sum().clamp_min(1e-12)
        loss = loss + aux_coef * aux
        aux_value = float(aux.detach())
    return StepResult(loss=loss, nmse=[float(t.detach()) for t in terms], aux=aux_value, z=z.detach())


def group_l0(z: torch.Tensor, sae: MatryoshkaBatchTopKSAE) -> list[float]:
    active = z > 0
    return [float(active[:, s:e].sum(1).float().mean()) for s, e in sae.config.group_ranges]


class Trainer:
    """One SAE's optimiser, schedule, dead tracker, theta estimate, metrics log and checkpoints."""

    def __init__(self, sae: MatryoshkaBatchTopKSAE, config: TrainConfig, run_dir: Path, device: torch.device):
        run_dir.mkdir(parents=True, exist_ok=True)
        (run_dir / "train_config.json").write_text(json.dumps(to_json_dict(config), indent=1) + "\n")
        self.sae, self.config, self.run_dir, self.device = sae.to(device).train(), config, run_dir, device
        self.opt = torch.optim.Adam(sae.parameters(), lr=config.lr, betas=(0.9, 0.999))
        self.dead = DeadTracker(sae.config.d_sae, config.dead_window_tokens, device)
        self.theta = ThresholdEstimator(config.theta_window_steps)
        self.window_start, self.window_tokens = time.perf_counter(), 0
        self.steps_done = 0

    def step(self, step: int, x: torch.Tensor, force_log: bool = False) -> None:
        sae, config = self.sae, self.config
        for group in self.opt.param_groups:
            group["lr"] = lr_at(step, config)
        result = matryoshka_step(sae, sae.normalize(x), self.dead.dead_mask(), config.aux_coef)
        self.opt.zero_grad(set_to_none=True)
        result.loss.backward()
        sae.project_decoder_grad()
        torch.nn.utils.clip_grad_norm_(sae.parameters(), config.grad_clip)
        self.opt.step()
        sae.normalize_decoder()
        self.dead.update(result.z)
        self.theta.update(result.z)
        self.window_tokens += x.shape[0]
        self.steps_done = step + 1
        last = step == config.steps - 1
        if step % config.log_every == 0 or last or force_log:
            self._log(step, result)
        if (step + 1) % config.checkpoint_every == 0 and not last:
            _checkpoint(sae, self.theta, self.run_dir, step + 1, config.keep_checkpoints)

    def _log(self, step: int, result: StepResult) -> None:
        now = time.perf_counter()
        dead_mask = self.dead.dead_mask()
        ranges = self.sae.config.group_ranges
        record = {
            "step": step, "tokens": (step + 1) * self.config.batch_size, "loss": float(result.loss.detach()),
            "nmse": result.nmse, "aux": result.aux,
            "l0": float((result.z > 0).sum(1).float().mean()), "l0_group": group_l0(result.z, self.sae),
            "dead": float(dead_mask.float().mean()),
            "dead_group": [float(dead_mask[s:e].float().mean()) for s, e in ranges],
            "theta": self.theta.value, "lr": lr_at(step, self.config),
            "tokens_per_s": self.window_tokens / max(now - self.window_start, 1e-9),
            "gpu_mem_gb": torch.cuda.max_memory_allocated() / 2**30 if self.device.type == "cuda" else None,
        }
        with (self.run_dir / "metrics.jsonl").open("a") as f:
            f.write(json.dumps(record) + "\n")
        self.window_start, self.window_tokens = now, 0

    def finish(self, seconds: float) -> dict:
        sae = self.sae
        sae.theta.fill_(self.theta.value)
        sae.eval()
        sid = save_sae(sae, self.run_dir, {"train": to_json_dict(self.config), "steps_done": self.steps_done,
                                           "train_seconds": seconds})
        torch.save(self.dead.since.cpu(), self.run_dir / "tokens_since_fired.pt")
        return {"sae_id": sid, "steps": self.steps_done, "seconds": seconds, "theta": self.theta.value}


def train_many(saes: list[MatryoshkaBatchTopKSAE], batches: Iterator[torch.Tensor], config: TrainConfig,
               run_dirs: list[Path], device: torch.device, max_seconds: float | None = None) -> list[dict]:
    """Trains several SAEs on one stream whose batches concatenate their inputs along the last dim
    (e.g. layers 10 and 11 from one backbone pass): SAE i reads columns [i*d_in, (i+1)*d_in)."""
    torch.backends.cuda.matmul.allow_tf32 = True
    trainers = [Trainer(sae, config, run_dir, device) for sae, run_dir in zip(saes, run_dirs)]
    started = time.perf_counter()
    for step in range(config.steps):
        x = next(batches).to(device, non_blocking=True)
        out_of_time = max_seconds is not None and time.perf_counter() - started > max_seconds
        for i, trainer in enumerate(trainers):
            d = trainer.sae.config.d_in
            trainer.step(step, x[:, i * d:(i + 1) * d], force_log=out_of_time)
        if out_of_time:
            break
    seconds = time.perf_counter() - started
    return [trainer.finish(seconds) for trainer in trainers]


def train(sae: MatryoshkaBatchTopKSAE, batches: Iterator[torch.Tensor], config: TrainConfig, run_dir: Path,
          device: torch.device, max_seconds: float | None = None) -> dict:
    """Trains in place on raw-space token batches (normalised here with the SAE's fitted mu and c)."""
    return train_many([sae], batches, config, [run_dir], device, max_seconds)[0]


def _checkpoint(sae: MatryoshkaBatchTopKSAE, theta: ThresholdEstimator, run_dir: Path, step: int, keep: int) -> None:
    saved_theta = float(sae.theta)
    sae.theta.fill_(theta.value)
    save_sae(sae, run_dir / f"ckpt-{step:07d}", {"step": step})
    sae.theta.fill_(saved_theta)
    old = sorted(run_dir.glob("ckpt-*"))[:-keep]
    for path in old:
        shutil.rmtree(path)
