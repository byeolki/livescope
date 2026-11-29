"""Held-out detection scoring (design 03 section 8.3): per trial 8 held-out positives (ranks 13-28, disjoint
halves), 4 hard negatives (top crops of other same-group features) and 4 easy negatives (random patches where
the feature is inactive), shuffled into a numbered 4x4 grid; confidence = mean balanced accuracy of 2 trials."""
from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass

import numpy as np

from livescope_ml.seeding import derive_seed

POSITIVE_RANKS = tuple(range(12, 28))  # 0-based ranks 12..27 = ranks 13-28
TRIALS = 2
POSITIVES_PER_TRIAL = 8
HARD_PER_TRIAL = 4
EASY_PER_TRIAL = 4
SHOWN_CONFIDENCE = 0.75
SHOWN_CONSISTENCY = 3
MIN_EXAMPLE_IMAGES = 28


@dataclass(frozen=True)
class CropRef:
    """A crop to render: (feature, rank) of a top example, or an (image id, patch) easy negative."""

    kind: str  # "top" or "patch"
    feature: int = -1
    rank: int = -1
    image_id: str = ""
    patch: int = -1


@dataclass(frozen=True)
class Trial:
    feature: int
    index: int
    cells: tuple[CropRef, ...]  # grid order: cell i shows number i + 1
    is_positive: tuple[bool, ...]


def build_trials(feature: int, same_group_features: Sequence[int],
                 easy_sampler: Callable[[int, np.random.Generator, int], list[tuple[str, int]]],
                 seed: int = 0) -> list[Trial]:
    """Two trials; positives split into disjoint halves; hard negatives are rank-1 crops of distinct other
    features of the same group; easy negatives come from `easy_sampler(feature, rng, n)`."""
    rng = np.random.default_rng(derive_seed("score-trials", seed, feature))
    positives = list(rng.permutation(POSITIVE_RANKS))
    others = [f for f in same_group_features if f != feature]
    if len(others) < HARD_PER_TRIAL * TRIALS:
        raise ValueError(f"feature {feature}: not enough same-group features for hard negatives")
    hard = list(rng.choice(others, size=HARD_PER_TRIAL * TRIALS, replace=False))
    easy = easy_sampler(feature, rng, EASY_PER_TRIAL * TRIALS)
    trials = []
    for t in range(TRIALS):
        cells = [CropRef("top", feature=feature, rank=int(r))
                 for r in positives[t * POSITIVES_PER_TRIAL:(t + 1) * POSITIVES_PER_TRIAL]]
        cells += [CropRef("top", feature=int(h), rank=0) for h in hard[t * HARD_PER_TRIAL:(t + 1) * HARD_PER_TRIAL]]
        cells += [CropRef("patch", image_id=i, patch=p) for i, p in easy[t * EASY_PER_TRIAL:(t + 1) * EASY_PER_TRIAL]]
        truth = [True] * POSITIVES_PER_TRIAL + [False] * (HARD_PER_TRIAL + EASY_PER_TRIAL)
        order = rng.permutation(len(cells))
        trials.append(Trial(feature, t, tuple(cells[i] for i in order), tuple(truth[i] for i in order)))
    return trials


def balanced_accuracy(matches: set[int], is_positive: Sequence[bool]) -> float:
    """(TPR + TNR) / 2 with `matches` as 1-based cell numbers. With 8 + 8 cells it is a multiple of 1/16."""
    pos = [i + 1 for i, p in enumerate(is_positive) if p]
    neg = [i + 1 for i, p in enumerate(is_positive) if not p]
    tpr = sum(n in matches for n in pos) / len(pos)
    tnr = sum(n not in matches for n in neg) / len(neg)
    return (tpr + tnr) / 2


def confidence(trial_scores: Sequence[float | None]) -> float | None:
    """Mean over trials (a multiple of 1/32 for two trials); None if any trial failed to parse."""
    if not trial_scores or any(s is None for s in trial_scores):
        return None
    return float(np.mean(trial_scores))


def label_shown(conf: float | None, consistency: int | None, threshold: float = SHOWN_CONFIDENCE) -> bool:
    return conf is not None and consistency is not None and conf >= threshold and consistency >= SHOWN_CONSISTENCY


def easy_sampler_from_pool(active_sets: dict[str, list[set[int]]]) -> Callable[[int, np.random.Generator, int], list]:
    """Random (image, patch) pairs from a pool where the feature is not among the patch's active features."""
    images = sorted(active_sets)

    def sample(feature: int, rng: np.random.Generator, n: int) -> list[tuple[str, int]]:
        out: list[tuple[str, int]] = []
        for _ in range(1000 * n):
            image = images[int(rng.integers(len(images)))]
            patch = int(rng.integers(len(active_sets[image])))
            if feature not in active_sets[image][patch] and (image, patch) not in out:
                out.append((image, patch))
                if len(out) == n:
                    return out
        raise RuntimeError(f"feature {feature}: could not find {n} inactive patches")

    return sample
