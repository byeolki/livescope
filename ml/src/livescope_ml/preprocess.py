"""The app's preprocessing, reproduced in Python: centre square crop, then resize to the model input."""
from __future__ import annotations

import numpy as np
import torch
from PIL import Image

# vImage's high-quality scaler is Lanczos-based; PIL's Lanczos is the closest match. The app's
# preprocessing test only needs cosine >= 0.99, which a channel swap fails and a resampler change does not.
RESAMPLE = Image.Resampling.LANCZOS


def centre_square(image: Image.Image) -> Image.Image:
    w, h = image.size
    side = min(w, h)
    left, top = (w - side) // 2, (h - side) // 2
    return image.crop((left, top, left + side, top + side))


def app_view(image: Image.Image, size: int = 224) -> Image.Image:
    return centre_square(image.convert("RGB")).resize((size, size), RESAMPLE)


def to_tensor01(image: Image.Image) -> torch.Tensor:
    """PIL RGB -> [3, H, W] float in [0, 1]."""
    return torch.from_numpy(np.asarray(image.convert("RGB"), dtype=np.float32) / 255.0).permute(2, 0, 1).contiguous()
