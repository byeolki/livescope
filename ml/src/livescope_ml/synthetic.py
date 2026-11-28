"""Deterministic generated images for tests, parity and the stub set (no dataset needed)."""
from __future__ import annotations

import numpy as np
import torch
from PIL import Image, ImageDraw


def generated_images(size: int = 224, seed: int = 0) -> torch.Tensor:
    """4 structured images (gradient, checkerboard, rings, smooth blobs) + 4 uniform noise, [8, 3, S, S] in [0, 1]."""
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:size, 0:size] / size
    checker = (np.floor(xx * (8 + seed)) + np.floor(yy * (8 + seed))) % 2
    r = np.sqrt((xx - 0.5) ** 2 + (yy - 0.5) ** 2)
    low = rng.random((3, 7, 7))
    blobs = np.kron(low, np.ones((size // 7 + 1, size // 7 + 1)))[:, :size, :size]
    phase = rng.random()
    images = [
        np.stack([xx, yy, 1 - xx]) if seed % 2 == 0 else np.stack([1 - yy, xx, yy]),
        np.stack([checker, checker * 0.5, 1 - checker]),
        np.stack([np.sin(r * 40 + phase) * 0.5 + 0.5, r, np.cos(xx * 20 + phase) * 0.5 + 0.5]),
        np.clip(blobs + 0.1 * rng.standard_normal((3, size, size)), 0, 1),
    ]
    images += [rng.random((3, size, size)) for _ in range(4)]
    return torch.tensor(np.stack(images), dtype=torch.float32)


def quantize_8bit(images01: torch.Tensor) -> torch.Tensor:
    """Round to 8-bit levels, matching what an 8-bit image input delivers to Core ML."""
    return (images01 * 255).round().clamp(0, 255) / 255


def to_pil(image01: torch.Tensor) -> Image.Image:
    array = (image01.permute(1, 2, 0).numpy() * 255).round().clip(0, 255).astype(np.uint8)
    return Image.fromarray(array, "RGB")


def fixture_frame(width: int = 1280, height: int = 720, seed: int = 7) -> Image.Image:
    """A colourful landscape frame whose red and blue regions differ, so a channel swap is detectable."""
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:height, 0:width]
    base = np.stack([xx / width, 0.3 + 0.4 * yy / height, 1 - xx / width], -1) * 200
    base += rng.normal(0, 6, base.shape)
    image = Image.fromarray(base.clip(0, 255).astype(np.uint8), "RGB")
    draw = ImageDraw.Draw(image)
    draw.ellipse((420, 160, 700, 440), fill=(230, 30, 30))
    draw.rectangle((720, 220, 900, 560), fill=(20, 40, 220))
    draw.rectangle((300, 480, 980, 540), fill=(250, 220, 40))
    for i in range(12):
        x = 330 + i * 52
        draw.line((x, 120, x + 40, 160), fill=(20, 160, 60), width=6)
    return image
