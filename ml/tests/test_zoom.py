import json

import numpy as np

from livescope_ml.cli import main
from livescope_ml.zoom import NO_FEATURE, Level, build_rail, image_zoom_metrics, map_dominant, slot_scores
from tests.stub_pipeline import stub_with_stats  # noqa: F401

# 10 features: G0 = 0-3, G1 = 4-6, G2 = 7-9
GROUPS_OF = np.array([0, 0, 0, 0, 1, 1, 1, 2, 2, 2])
ELIGIBLE = np.ones(10, dtype=bool)


def test_scores_are_capped_and_averaged_over_patches():
    ids = np.array([[0, 7], [0, 1]])
    vals = np.array([[4.0, 1.0], [1.0, 0.0]])
    scale = np.ones(10) * 2
    s = slot_scores(ids, vals, scale, 10)
    assert np.isclose(s[0], (1.5 + 0.5) / 2) and np.isclose(s[7], 0.25) and s[1] == 0


def test_rail_reserves_newest_group_slots():
    scores = np.array([0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2, 0.15, 0.1])
    coarse = build_rail(scores, GROUPS_OF, ELIGIBLE, Level.COARSE)
    assert coarse.features == [0, 1, 2, 3] and not any(coarse.reserved)  # only 4 G0 features exist
    mid = build_rail(scores, GROUPS_OF, ELIGIBLE, Level.MID)
    assert mid.features == [4, 5, 6, 0, 1] and mid.reserved == [True] * 3 + [False] * 2
    fine = build_rail(scores, GROUPS_OF, ELIGIBLE, Level.FINE)
    assert fine.features == [7, 8, 9, 0, 1]
    no_dense = ELIGIBLE.copy()
    no_dense[0] = False
    assert 0 not in build_rail(scores, GROUPS_OF, no_dense, Level.COARSE).features


def test_map_change_and_fine_only_coverage_known_case():
    # 4 patches; G0 feature 0 covers patches 0-1, G2 feature 7 dominates patch 1 and 2 at Fine
    z = np.zeros((4, 10))
    z[0, 0], z[1, 0], z[1, 7], z[2, 7] = 1.0, 0.5, 2.0, 1.0
    ids = np.array([[0, 7], [7, 0], [7, 1], [1, 2]])
    vals = np.array([[1.0, 0.0], [2.0, 0.5], [1.0, 0.0], [0.0, 0.0]])
    m = image_zoom_metrics(z, ids, vals, np.ones(10), GROUPS_OF, ELIGIBLE)
    # Coarse: rail [0] -> dominant [0, 0, -, -]; Fine: rail [7, 0] -> dominant [0, 7, 7, -]
    assert m["coarse_rail"] == [0] and m["fine_rail"] == [7, 0]
    assert np.isclose(m["map_change"], 2 / 3)  # patches 0-2 covered; 1 and 2 changed
    assert np.isclose(m["fine_only_coverage"], 2 / 4)
    dom = map_dominant(z, build_rail(slot_scores(ids, vals, np.ones(10), 10), GROUPS_OF, ELIGIBLE, Level.FINE), np.ones(10))
    assert dom[3] == NO_FEATURE


def test_zoom_and_demo_image_cli_on_stub(stub_with_stats, tmp_path):
    stub, images, stats = stub_with_stats
    out = tmp_path / "zoom.json"
    assert main(["zoom-check", "--sae", str(stub), "--stats", str(stats), "--images", str(images), "--out", str(out),
                 "--device", "cpu", "--workers", "0"]) == 0
    summary = json.loads(out.read_text())["summary"]
    assert summary["images"] == 16 and {"map_change_median", "fine_only_coverage_median", "pass"} <= set(summary)
    demo = tmp_path / "demo"
    assert main(["demo-image", "--sae", str(stub), "--stats", str(stats), "--images", str(images), "--limit", "1",
                 "--out", str(demo), "--device", "cpu"]) == 0
    assert sorted(p.name.split("-")[-1] for p in demo.glob("*.png")) == ["coarse.png", "fine.png", "mid.png"]


def test_readout_cli_compares_pytorch_and_coreml_on_stub(stub_with_stats, tmp_path):
    stub, images, stats = stub_with_stats
    one = tmp_path / "one"
    one.mkdir()
    (one / "a.jpg").write_bytes(sorted(images.glob("*.jpg"))[0].read_bytes())
    out = tmp_path / "readout.json"
    assert main(["readout", "--set", str(stub), "--stats", str(stats), "--images", str(one), "--out", str(out)]) == 0
    doc = json.loads(out.read_text())
    assert [lv["level"] for lv in doc["images"][0]["levels"]] == ["coarse", "mid", "fine"]
    assert doc["images"][0]["sha256"] and doc["max_abs_diff"]["original"] < 0.05
    first = doc["images"][0]["levels"][0]
    assert set(first["pytorch_fp32_cpu"]["rows"]) == {"original", "ablated", "control"}


def test_demo_image_runs_from_the_set_catalog_and_a_single_photo(tmp_path):
    from tests.stubset import stub_dir

    stub = stub_dir()
    photo = tmp_path / "photo.jpg"
    from livescope_ml.synthetic import generated_images, to_pil

    to_pil(generated_images(300, seed=2)[0]).save(photo, quality=90)
    out = tmp_path / "demo"
    assert main(["demo-image", "--sae", str(stub), "--images", str(photo), "--level", "fine", "--out", str(out),
                 "--device", "cpu", "--workers", "0"]) == 0
    assert (out / "photo-fine.png").exists()


def test_gallery_renders_levels_ablation_index_and_credits(tmp_path):
    from livescope_ml.data.openimages import CC_BY_2, ImageRecord, Subset, write_subset_csv
    from livescope_ml.gallery import NO_WARRANTY
    from livescope_ml.synthetic import generated_images, to_pil
    from tests.stubset import stub_dir

    photo = tmp_path / "abcdef0123456789.jpg"
    to_pil(generated_images(300, seed=3)[2]).save(photo, quality=90)
    subset = tmp_path / "subset.csv"
    write_subset_csv(Subset(stats=[ImageRecord("abcdef0123456789", "Ann", "https://a.example", "https://o.example",
                                               CC_BY_2)], causal=[]), subset)
    out = tmp_path / "gallery"
    assert main(["gallery", "--set", str(stub_dir()), "--photo", f"rings={photo}", "--ablate", "rings=#6",
                 "--subset", str(subset), "--out", str(out)]) == 0
    assert sorted(p.name for p in out.glob("*.jpg")) == [
        "rings-coarse.jpg", "rings-fine-ablate-stub-feature-6.jpg", "rings-fine.jpg", "rings-mid.jpg"]
    credits = (out / "ATTRIBUTION.md").read_text()
    assert "Ann" in credits and "https://o.example" in credits and NO_WARRANTY in credits and "Changes" in credits
    assert "rings-fine-ablate-stub-feature-6.jpg" in (out / "index.md").read_text()
