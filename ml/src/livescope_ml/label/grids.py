"""VLM inputs (design 03 section 8): 4x3 label grid of ranks 1-12, 2x2 outlined full-image grid for G0/G1,
and the numbered 4x4 scoring grid of 16 crops."""
from __future__ import annotations

import numpy as np
from PIL import Image, ImageDraw, ImageFont

CELL = 128
LABEL_COLS, LABEL_ROWS = 4, 3
SCORE_SIDE = 4
FULL_CELL = 256
OUTLINE = (230, 20, 20)
NUMBER_BOX = 30


def _font(size: int) -> ImageFont.ImageFont:
    try:
        return ImageFont.load_default(size=size)
    except TypeError:
        return ImageFont.load_default()


def label_grid(crops: list[Image.Image]) -> Image.Image:
    """512x384 grid of up to 12 crops (128 px each), row-major in rank order."""
    grid = Image.new("RGB", (LABEL_COLS * CELL, LABEL_ROWS * CELL), (255, 255, 255))
    for i, crop in enumerate(crops[: LABEL_COLS * LABEL_ROWS]):
        r, c = divmod(i, LABEL_COLS)
        grid.paste(crop.resize((CELL, CELL)), (c * CELL, r * CELL))
    return grid


def outline_mask(view: Image.Image, active: np.ndarray, cell: int = FULL_CELL) -> Image.Image:
    """Full image (app view) with the boundary of the active-patch region drawn in red. active: [n, n] bool."""
    n = active.shape[0]
    image = view.resize((cell, cell)).convert("RGB")
    draw = ImageDraw.Draw(image)
    step = cell / n
    for r in range(n):
        for c in range(n):
            if not active[r, c]:
                continue
            x0, y0, x1, y1 = c * step, r * step, (c + 1) * step, (r + 1) * step
            if r == 0 or not active[r - 1, c]:
                draw.line((x0, y0, x1, y0), fill=OUTLINE, width=2)
            if r == n - 1 or not active[r + 1, c]:
                draw.line((x0, y1 - 1, x1, y1 - 1), fill=OUTLINE, width=2)
            if c == 0 or not active[r, c - 1]:
                draw.line((x0, y0, x0, y1), fill=OUTLINE, width=2)
            if c == n - 1 or not active[r, c + 1]:
                draw.line((x1 - 1, y0, x1 - 1, y1), fill=OUTLINE, width=2)
    return image


def full_image_grid(outlined: list[Image.Image]) -> Image.Image:
    grid = Image.new("RGB", (2 * FULL_CELL, 2 * FULL_CELL), (255, 255, 255))
    for i, image in enumerate(outlined[:4]):
        r, c = divmod(i, 2)
        grid.paste(image.resize((FULL_CELL, FULL_CELL)), (c * FULL_CELL, r * FULL_CELL))
    return grid


def scoring_grid(crops: list[Image.Image]) -> Image.Image:
    """512x512 grid; cell i (row-major) holds crops[i] with the number i + 1 drawn in its top-left corner."""
    if len(crops) != SCORE_SIDE * SCORE_SIDE:
        raise ValueError("a scoring grid needs exactly 16 crops")
    grid = Image.new("RGB", (SCORE_SIDE * CELL, SCORE_SIDE * CELL), (255, 255, 255))
    draw = ImageDraw.Draw(grid)
    font = _font(18)
    for i, crop in enumerate(crops):
        r, c = divmod(i, SCORE_SIDE)
        x, y = c * CELL, r * CELL
        grid.paste(crop.resize((CELL, CELL)), (x, y))
        draw.rectangle((x, y, x + NUMBER_BOX, y + NUMBER_BOX - 8), fill=(255, 255, 255))
        draw.text((x + 3, y + 1), str(i + 1), fill=(0, 0, 0), font=font)
    return grid
