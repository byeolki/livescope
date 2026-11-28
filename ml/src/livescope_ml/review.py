"""Owner review sheets (design 03 section 8.4). M1: unlabelled static HTML, 50 features x 12 crops; the owner
marks meaningful y/n in the page and downloads a CSV (no server, nothing is opened by this code)."""
from __future__ import annotations

import base64
import html
import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from livescope_ml.seeding import derive_seed

SAMPLE_SIZE = 50
CROPS_PER_FEATURE = 12
MIN_EXAMPLE_IMAGES = 12


@dataclass(frozen=True)
class ReviewSample:
    features: list[int]
    eligible: int
    excluded_below_floor: int  # non-dead features with fewer than MIN_EXAMPLE_IMAGES example images


def sample_unlabelled(image_counts: np.ndarray, seed: int = 0, size: int = SAMPLE_SIZE,
                      floor: int = MIN_EXAMPLE_IMAGES) -> ReviewSample:
    """Uniform seeded sample of features active in >= `floor` distinct images (sorted ids for a stable sheet)."""
    eligible = np.nonzero(image_counts >= floor)[0]
    alive = int((image_counts > 0).sum())
    rng = np.random.default_rng(derive_seed("review-unlabelled", seed))
    chosen = rng.choice(eligible, size=min(size, eligible.size), replace=False) if eligible.size else eligible
    return ReviewSample(sorted(int(f) for f in chosen), int(eligible.size), alive - int(eligible.size))


def review_crop_path(crops_dir: Path, feature: int, rank: int) -> Path:
    return crops_dir / "review" / f"{feature:05d}" / f"{rank:02d}.jpg"


def build_unlabelled_sheet(sample: ReviewSample, crops_dir: Path, out_html: Path, layer: int, sae_id: str) -> Path:
    """Self-contained HTML (crops inlined) plus a CSV template next to it."""
    cards = []
    for f in sample.features:
        imgs = []
        for rank in range(CROPS_PER_FEATURE):
            path = review_crop_path(crops_dir, f, rank)
            if path.exists():
                data = base64.b64encode(path.read_bytes()).decode()
                imgs.append(f'<img src="data:image/jpeg;base64,{data}" width="128" height="128" alt="">')
        cards.append(
            f'<section class="f" data-id="{f}"><h2>Feature #{f}</h2><div class="g">{"".join(imgs)}</div>'
            f'<label><input type="radio" name="m{f}" value="y"> meaningful</label> '
            f'<label><input type="radio" name="m{f}" value="n"> not meaningful</label></section>')
    ids = json.dumps(sample.features)
    page = f"""<!doctype html><html lang="en"><meta charset="utf-8">
<title>LiveScope M1 review, layer {layer}</title>
<style>body{{font:15px system-ui;margin:24px;max-width:900px}}.g{{display:grid;grid-template-columns:repeat(6,128px);gap:4px;margin:8px 0}}
section{{border-top:1px solid #ccc;padding:12px 0}}h2{{font-size:16px;margin:0}}</style>
<h1>LiveScope M1 unlabelled review: layer {layer}, SAE {html.escape(sae_id)}</h1>
<p>{len(sample.features)} features sampled uniformly from {sample.eligible} features with at least {MIN_EXAMPLE_IMAGES}
example images; {sample.excluded_below_floor} non-dead features fell below that floor and are not in the sample.
The red box marks the active patch. Mark each feature, then press the button to save the CSV.</p>
{"".join(cards)}
<p><button id="save">Download review CSV</button></p>
<script>
const ids = {ids};
document.getElementById('save').onclick = () => {{
  const rows = ['feature_id,meaningful'].concat(ids.map(id => {{
    const c = document.querySelector('input[name="m' + id + '"]:checked');
    return id + ',' + (c ? c.value : '');
  }}));
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([rows.join('\\n') + '\\n'], {{type: 'text/csv'}}));
  a.download = 'review-m1-layer{layer}.csv';
  a.click();
}};
</script></html>
"""
    out_html.parent.mkdir(parents=True, exist_ok=True)
    out_html.write_text(page, encoding="utf-8")
    out_html.with_suffix(".csv").write_text("feature_id,meaningful\n" + "".join(f"{f},\n" for f in sample.features))
    return out_html
