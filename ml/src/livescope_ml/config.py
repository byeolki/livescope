"""Typed configs with JSON round-trips; validation happens here, at the boundary."""
from __future__ import annotations

import json
from dataclasses import asdict, dataclass, field, fields
from pathlib import Path
from typing import Any, TypeVar

T = TypeVar("T")

# Model contract (docs/design/04-model-contract.md). Contract 2 (ADR-046) changed only the top-k slots.
CONTRACT_VERSION = 2
CONTRACT_SLOTS = (26, 15, 7)


@dataclass(frozen=True)
class SAEConfig:
    d_in: int = 384
    d_sae: int = 8192
    groups: tuple[int, ...] = (512, 2048, 8192)
    slots: tuple[int, ...] = CONTRACT_SLOTS
    k: int = 32
    k_aux: int = 512
    layer: int = 10
    input_size: int = 224
    backbone: str = "dinov2_vits14_reg"

    def __post_init__(self) -> None:
        object.__setattr__(self, "groups", tuple(self.groups))
        object.__setattr__(self, "slots", tuple(self.slots))
        if list(self.groups) != sorted(set(self.groups)) or self.groups[-1] != self.d_sae:
            raise ValueError(f"groups must be strictly increasing and end at d_sae: {self.groups}")
        if len(self.slots) != len(self.groups) or min(self.slots) < 1:
            raise ValueError(f"need one positive slot count per group: {self.slots}")
        widths = group_widths(self.groups)
        if any(s > w for s, w in zip(self.slots, widths)):
            raise ValueError(f"slots {self.slots} exceed group widths {widths}")
        if not 0 < self.k <= self.d_sae:
            raise ValueError(f"k out of range: {self.k}")

    @property
    def group_ranges(self) -> list[tuple[int, int]]:
        starts = (0, *self.groups[:-1])
        return list(zip(starts, self.groups))


def group_widths(groups: tuple[int, ...]) -> list[int]:
    starts = (0, *groups[:-1])
    return [end - start for start, end in zip(starts, groups)]


@dataclass(frozen=True)
class TrainConfig:
    sae: SAEConfig = field(default_factory=SAEConfig)
    tokens: int = 200_000_000
    batch_size: int = 4096
    lr: float = 2e-4
    warmup_steps: int = 1000
    decay_fraction: float = 0.2
    grad_clip: float = 1.0
    aux_coef: float = 1 / 32
    dead_window_tokens: int = 5_000_000
    theta_window_steps: int = 2000
    log_every: int = 500
    checkpoint_every: int = 2500
    keep_checkpoints: int = 3
    seed: int = 0

    def __post_init__(self) -> None:
        if isinstance(self.sae, dict):
            object.__setattr__(self, "sae", SAEConfig(**self.sae))
        if self.batch_size < 1 or self.tokens < self.batch_size:
            raise ValueError("tokens must cover at least one batch")
        if not 0 <= self.decay_fraction <= 1:
            raise ValueError("decay_fraction must be in [0, 1]")

    @property
    def steps(self) -> int:
        return self.tokens // self.batch_size


def to_json_dict(config: Any) -> dict[str, Any]:
    return asdict(config)


def from_json_dict(cls: type[T], data: dict[str, Any]) -> T:
    known = {f.name for f in fields(cls)}  # type: ignore[arg-type]
    unknown = set(data) - known
    if unknown:
        raise ValueError(f"unknown {cls.__name__} keys: {sorted(unknown)}")
    return cls(**data)


def save_json(config: Any, path: Path) -> None:
    path.write_text(json.dumps(to_json_dict(config), indent=1) + "\n")


def load_json(cls: type[T], path: Path) -> T:
    return from_json_dict(cls, json.loads(path.read_text()))
