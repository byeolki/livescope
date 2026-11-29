"""Crop windows around patches (design 03 section 8.1): 6x6-patch window centred on the patch and shifted to
stay inside the centre square, cut from the original image; 80 px q60 app thumbnails and 128 px review crops."""
from __future__ import annotations

import io

from PIL import Image, ImageDraw

from livescope_ml.backbone import PATCH

WINDOW_PATCHES = 6
THUMB_SIZE = 80
THUMB_QUALITY = 60
REVIEW_SIZE = 128
BOX_WIDTH = 2
BOX_COLOUR = (230, 20, 20)


def window_in_view(patch: int, grid: int) -> tuple[int, int, int, int]:
    """(left, top, right, bottom) of the crop window in model-input pixels, plus nothing else."""
    size = grid * PATCH
    window = WINDOW_PATCHES * PATCH
    row, col = divmod(patch, grid)
    cx, cy = (col + 0.5) * PATCH, (row + 0.5) * PATCH
    left = int(min(max(cx - window / 2, 0), size - window))
    top = int(min(max(cy - window / 2, 0), size - window))
    return left, top, left + window, top + window


def view_to_original(box: tuple[float, float, float, float], grid: int, width: int, height: int):
    side = min(width, height)
    ox, oy = (width - side) / 2, (height - side) / 2
    s = side / (grid * PATCH)
    return tuple(ox + v * s if i % 2 == 0 else oy + v * s for i, v in enumerate(box))


def crop_window(image: Image.Image, patch: int, grid: int) -> Image.Image:
    box = view_to_original(window_in_view(patch, grid), grid, *image.size)
    return image.crop(tuple(round(v) for v in box))


def thumbnail_jpeg(image: Image.Image, patch: int, grid: int, quality: int = THUMB_QUALITY) -> bytes:
    crop = crop_window(image, patch, grid).resize((THUMB_SIZE, THUMB_SIZE), Image.Resampling.LANCZOS)
    buffer = io.BytesIO()
    crop.save(buffer, "JPEG", quality=quality)
    return buffer.getvalue()


def review_crop(image: Image.Image, patch: int, grid: int) -> Image.Image:
    """128x128 crop with a 2 px red rectangle around the active patch."""
    left, top, _, _ = window_in_view(patch, grid)
    crop = crop_window(image, patch, grid).resize((REVIEW_SIZE, REVIEW_SIZE), Image.Resampling.LANCZOS)
    row, col = divmod(patch, grid)
    s = REVIEW_SIZE / (WINDOW_PATCHES * PATCH)
    x0, y0 = (col * PATCH - left) * s, (row * PATCH - top) * s
    draw = ImageDraw.Draw(crop)
    draw.rectangle((x0, y0, x0 + PATCH * s - 1, y0 + PATCH * s - 1), outline=BOX_COLOUR, width=BOX_WIDTH)
    return crop


def thumb_path(crops_dir, feature: int, rank: int):
    return crops_dir / "thumbs" / f"{feature:05d}" / f"{rank:02d}.jpg"


def _render_one_image(args) -> tuple[int, int]:
    opener, items, grid, crops_dir, thumbs_per_feature, review_features, review_per_feature = args
    from livescope_ml.review import review_crop_path

    image = opener()
    thumbs = reviews = 0
    for f, rank, patch in items:
        if rank < thumbs_per_feature:
            path = thumb_path(crops_dir, f, rank)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(thumbnail_jpeg(image, patch, grid))
            thumbs += 1
        if f in review_features and rank < review_per_feature:
            path = review_crop_path(crops_dir, f, rank)
            path.parent.mkdir(parents=True, exist_ok=True)
            review_crop(image, patch, grid).save(path, "JPEG", quality=90)
            reviews += 1
    return thumbs, reviews


def render_example_crops(examples: dict, images: dict, grid: int, crops_dir, thumbs_per_feature: int,
                         review_features: set[int], review_per_feature: int, workers: int = 1) -> dict[str, int]:
    """Writes app thumbnails (top `thumbs_per_feature` ranks of every feature) and review crops (top
    `review_per_feature` of the sampled features). `examples` holds parallel lists from top_examples.parquet;
    `images` maps image id -> zero-arg loader of the upright original. Each image is decoded once."""
    from collections import defaultdict

    jobs = defaultdict(list)
    for f, rank, image_id, patch in zip(examples["feature"], examples["rank"], examples["image_id"], examples["patch"]):
        if rank < thumbs_per_feature or (f in review_features and rank < review_per_feature):
            jobs[image_id].append((int(f), int(rank), int(patch)))
    counts = {"thumbs": 0, "review": 0, "missing_images": sum(i not in images for i in jobs)}
    tasks = [(images[i], items, grid, crops_dir, thumbs_per_feature, review_features, review_per_feature)
             for i, items in jobs.items() if i in images]
    if workers <= 1:
        results = list(map(_render_one_image, tasks))
    else:
        from concurrent.futures import ProcessPoolExecutor

        with ProcessPoolExecutor(workers) as pool:
            results = list(pool.map(_render_one_image, tasks, chunksize=16))
    counts["thumbs"] = sum(t for t, _ in results)
    counts["review"] = sum(r for _, r in results)
    return counts
