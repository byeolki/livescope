import numpy as np
import pytest
import torch


@pytest.fixture(scope="session")
def classifier():
    from livescope_ml.backbone import load_classifier

    return load_classifier()


def generated_images(size: int = 224, seed: int = 0) -> torch.Tensor:
    """4 structured images (gradient, checkerboard, rings, smooth blobs) + 4 uniform noise, [8, 3, S, S] in [0, 1]."""
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:size, 0:size] / size
    checker = (np.floor(xx * 8) + np.floor(yy * 8)) % 2
    r = np.sqrt((xx - 0.5) ** 2 + (yy - 0.5) ** 2)
    low = rng.random((3, 7, 7))
    blobs = np.kron(low, np.ones((size // 7 + 1, size // 7 + 1)))[:, :size, :size]
    images = [
        np.stack([xx, yy, 1 - xx]),
        np.stack([checker, checker * 0.5, 1 - checker]),
        np.stack([np.sin(r * 40) * 0.5 + 0.5, r, np.cos(xx * 20) * 0.5 + 0.5]),
        np.clip(blobs + 0.1 * rng.standard_normal((3, size, size)), 0, 1),
    ]
    images += [rng.random((3, size, size)) for _ in range(4)]
    return torch.tensor(np.stack(images), dtype=torch.float32)
