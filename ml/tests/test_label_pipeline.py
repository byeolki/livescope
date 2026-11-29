"""Label -> score -> labelled bundle on the stub set and generated images, with a fake VLM in place of vLLM."""
import json
import re

import pytest

from livescope_ml.cli import main
from livescope_ml.data.openimages import CC_BY_2, ImageRecord, Subset, write_subset_csv
from livescope_ml.label.vlm import SubprocessVLM
from livescope_ml.synthetic import generated_images, to_pil
from tests.stubset import stub_dir


@pytest.fixture
def fake_vlm(monkeypatch):
    calls = []

    def generate(self, requests):
        calls.append(len(requests))
        replies = {}
        for r in requests:
            if r.id.startswith("label-"):
                f = int(r.id.split("-")[1])
                # every 5th feature answers badly twice -> label fails; every 3rd needs the retry
                if f % 5 == 0 or (f % 3 == 0 and "previous reply" not in r.prompt):
                    replies[r.id] = "I think it is grass"
                else:
                    replies[r.id] = json.dumps({"label": f"thing {f % 7}", "consistency": 4})
            else:
                replies[r.id] = json.dumps({"matches": list(range(1, 9))})
        return replies

    monkeypatch.setattr(SubprocessVLM, "generate", generate)
    return calls


def test_label_score_bundle_end_to_end(tmp_path, classifier, fake_vlm):
    stub = stub_dir()
    images = tmp_path / "images"
    images.mkdir()
    records = []
    for seed in range(5):
        for i, image in enumerate(generated_images(300, seed=seed)):
            image_id = f"img{seed}{i}"
            to_pil(image).save(images / f"{image_id}.jpg", quality=90)
            records.append(ImageRecord(image_id, "A", "u", "o", CC_BY_2))
    subset = tmp_path / "subset.csv"
    write_subset_csv(Subset(stats=records, causal=[]), subset)
    stats, labels = tmp_path / "stats", tmp_path / "labels"
    common = ["--subset", str(subset), "--images", str(images)]
    assert main(["stats", "--sae", str(stub), *common, "--out", str(stats), "--device", "cpu", "--workers", "0"]) == 0
    label_args = ["--sae", str(stub), "--stats", str(stats), *common, "--out", str(labels), "--vllm-python", "x",
                  "--model", "m", "--limit-features", "20", "--device", "cpu", "--workers", "1"]
    assert main(["label", *label_args]) == 0
    result = json.loads((labels / "labels.json").read_text())
    assert result["summary"]["requests"] == 20 and len(fake_vlm) == 2  # one pass + one retry batch
    failed = [f for f, v in result["labels"].items() if not v["label"]]
    assert all(int(f) % 5 == 0 for f in failed)
    assert any(re.match(r"thing \d", v["label"]) for v in result["labels"].values())
    assert (labels / "grids").exists() and list((labels / "grids").glob("label-*.jpg"))

    assert main(["score", *label_args]) == 0
    scores = json.loads((labels / "scores.json").read_text())["scores"]
    scored = [v for v in scores.values() if v["trials"]]
    assert scored
    # The fake VLM always answers cells 1-8; the shuffle decides how many of those are positives, so every
    # trial score sits on the 1/16 grid and every confidence on the 1/32 grid.
    for v in scored:
        assert all((t * 16).is_integer() for t in v["trials"]) and (v["confidence"] * 32).is_integer()

    (tmp_path / "metrics.json").write_text(json.dumps({"ev": [0.1, 0.2, 0.3], "l0": 32, "dead": 0.2}))
    crops = tmp_path / "crops"
    assert main(["crops", "--stats", str(stats), *common, "--out", str(crops)]) == 0
    catalog_dir = tmp_path / "FeatureCatalog"
    assert main(["bundle", "--labels", str(labels), "--threshold", "0.5", "--set", str(stub), "--stats", str(stats),
                 "--crops", str(crops), "--subset", str(subset), "--metrics", str(tmp_path / "metrics.json"),
                 "--out", str(catalog_dir)]) == 0
    catalog = json.loads((catalog_dir / "catalog.json").read_text())
    assert catalog["interim"] is False
    vlm_features = [f for f in catalog["features"] if f["labelSource"] == "vlm"]
    assert vlm_features and all(f["label"].startswith("thing") for f in vlm_features)
    shown = [f for f in vlm_features if f["labelShown"]]
    assert all(f["confidence"] >= 0.5 and f["consistency"] >= 3 for f in shown)
    assert all(len(f["thumbs"]) == catalog["thumbTiers"]["shown"] for f in shown if f["frequency"] > 0)
    assert main(["bundle", "--check", str(catalog_dir)]) == 0
