"""`demo-image`: the app's Map overlay at one level, the rail features and the causal table, as one PNG."""
from __future__ import annotations

import numpy as np
import torch
from PIL import Image, ImageDraw

from livescope_ml.ablation import causal_batch
from livescope_ml.frames import FeatureTable, Frame
from livescope_ml.synthetic import to_pil
from livescope_ml.zoom import NO_FEATURE, Level, build_rail, map_dominant, slot_scores

# Okabe-Ito hues (colour-blind safe), one per rail slot.
PALETTE = [(230, 159, 0), (86, 180, 233), (0, 158, 115), (240, 228, 66), (213, 94, 0)]
VIEW_PX = 448
PANEL_W = 360
TINT_ALPHA = 0.45


def render(frame: Frame, table: FeatureTable, level: Level, tail: torch.nn.Module, decoder_raw: torch.Tensor,
           classes: list[str], dense: torch.Tensor, ablate: int | None = None) -> Image.Image:
    """`ablate` overrides the ablated feature (default: the strongest rail feature at this level)."""
    z = frame.z.numpy()
    scores = slot_scores(frame.slot_ids, frame.slot_values, table.scale, z.shape[1])
    rail = build_rail(scores, table.groups_of, table.eligible, level)
    dominant = map_dominant(z, rail, table.scale)
    grid = int(round(z.shape[0] ** 0.5))

    view = np.asarray(to_pil(frame.view).resize((VIEW_PX, VIEW_PX), Image.Resampling.BICUBIC)).astype(np.float32)
    colour = np.zeros_like(view)
    mask = np.zeros(view.shape[:2], dtype=bool)
    cell = VIEW_PX // grid
    for p, f in enumerate(dominant):
        if f == NO_FEATURE:
            continue
        r, c = divmod(p, grid)
        colour[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = PALETTE[rail.features.index(int(f))]
        mask[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = True
    view[mask] = (1 - TINT_ALPHA) * view[mask] + TINT_ALPHA * colour[mask]

    canvas = Image.new("RGB", (VIEW_PX + PANEL_W, VIEW_PX), (250, 250, 250))
    canvas.paste(Image.fromarray(view.clip(0, 255).astype(np.uint8)), (0, 0))
    draw = ImageDraw.Draw(canvas)
    x, y = VIEW_PX + 16, 12
    draw.text((x, y), f"{frame.image_id}  level: {level.name.lower()}", fill=(20, 20, 20))
    y += 24
    for slot, f in enumerate(rail.features):
        draw.rectangle((x, y + 2, x + 12, y + 14), fill=PALETTE[slot])
        tag = " (reserved)" if rail.reserved[slot] else ""
        draw.text((x + 20, y), f"{table.name(f, max_label=26)}  G{table.groups_of[f]}  {scores[f]:.3f}{tag}", fill=(20, 20, 20))
        y += 20
    if rail.features or ablate is not None:
        feature = rail.features[0] if ablate is None else ablate
        batch = causal_batch(frame.residual, frame.z, decoder_raw, dense, seed=0, feature=feature)
        with torch.no_grad():
            probs = torch.softmax(tail(batch.residual).float(), -1)
        control = table.name(batch.control) if batch.control is not None else "a random direction"
        y += 12
        for title, row in (("Original", 0), (f"Without {table.name(batch.feature)}", 1), (f"Without {control}", 2)):
            draw.text((x, y), title, fill=(20, 20, 20))
            y += 18
            top = probs[row].topk(3)
            for p, c in zip(top.values.tolist(), top.indices.tolist()):
                draw.text((x + 12, y), f"{classes[c][:32]}  {p:.2f}", fill=(60, 60, 60))
                y += 16
            y += 6
    return canvas
