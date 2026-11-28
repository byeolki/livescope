import json

import numpy as np
import pytest

from livescope_ml import bundle
from livescope_ml.bundle import CatalogHeader, FeatureEntry, fit_ladder, validate_bundle, write_bundle
from livescope_ml.cli import main
from livescope_ml.config import SAEConfig
from livescope_ml.crops import thumbnail_jpeg
from livescope_ml.data.synsets import display_names
from livescope_ml.sae import MatryoshkaBatchTopKSAE
from livescope_ml.synthetic import generated_images, to_pil
from tests.stubset import stub_dir

CFG = SAEConfig()


_JPEGS = [thumbnail_jpeg(to_pil(image), 17 + i, 16) for i, image in enumerate(generated_images(224, seed=0))]


def jpeg(seed: int) -> bytes:
    return _JPEGS[seed % len(_JPEGS)]


def header(tiers=None, interim=False):
    return CatalogHeader(sae_id="0123456789ab", d_sae=CFG.d_sae, groups=CFG.groups, slots=CFG.slots, layer=10,
                         interim=interim, thumb_tiers=tiers or {"shown": 2, "other": 1},
                         metrics={"ev": [0.5, 0.6, 0.7], "l0": 32.0, "dead": 0.1})


def features(n_shown=3):
    group_of = np.searchsorted(np.array(CFG.groups), np.arange(CFG.d_sae), side="right")
    out = []
    for f in range(CFG.d_sae):
        entry = FeatureEntry(id=f, group=int(group_of[f]), frequency=0.0 if f % 10 == 0 else 0.01, scale=1.0, dense=False)
        if not entry.dead:
            if f < n_shown * 10 + 1 and f % 10 == 1:
                entry.label, entry.label_source, entry.label_shown = "thing", "manual", True
                entry.confidence, entry.consistency = 0.9, 4
                entry.thumbs = [(jpeg(f), 0), (jpeg(f + 1), 0)]
            else:
                entry.thumbs = [(jpeg(f), 0)]
        out.append(entry)
    return out


@pytest.fixture
def sae():
    s = MatryoshkaBatchTopKSAE(CFG)
    s.norm_c.fill_(0.5)
    return s


def write(tmp_path, sae, feats=None, **kw):
    attributions = [{"imageId": "x", "author": "a", "authorUrl": "", "originalUrl": "", "license": "l"}]
    write_bundle(tmp_path, header(**kw), feats or features(), sae.decoder_raw_space().detach().numpy(), attributions)
    return tmp_path


def test_valid_bundle_passes_and_classes_come_from_the_pinned_mapping(tmp_path, sae):
    write(tmp_path, sae)
    assert validate_bundle(tmp_path) == []
    assert json.loads((tmp_path / "classes.json").read_text()) == display_names()


def test_decoder_layout_is_w_dec_over_c(tmp_path, sae):
    write(tmp_path, sae)
    decoder = np.frombuffer((tmp_path / "decoder.f16").read_bytes(), dtype="<f2").reshape(CFG.d_sae, CFG.d_in)
    expected = (sae.W_dec.detach().numpy() / 0.5).astype(np.float16)
    assert np.array_equal(decoder, expected)
    assert np.allclose(np.linalg.norm(decoder.astype(np.float32), axis=1), 2.0, atol=1e-2)


def test_schema_and_tier_violations_are_reported(tmp_path, sae):
    feats = features()
    feats[5].thumbs = []  # non-dead "other" feature without its tier count
    write(tmp_path, sae, feats)
    assert any("feature 5" in e and "tier wants 1" in e for e in validate_bundle(tmp_path))
    catalog = json.loads((tmp_path / "catalog.json").read_text())
    del catalog["interim"]
    (tmp_path / "catalog.json").write_text(json.dumps(catalog))
    assert validate_bundle(tmp_path)[0].startswith("schema:")


def test_interim_must_not_carry_labels(tmp_path, sae):
    write(tmp_path, sae, interim=True)
    assert "interim catalog must have labelSource none everywhere" in validate_bundle(tmp_path)


def test_size_ladder_steps_down_until_it_fits(monkeypatch):
    feats = [FeatureEntry(id=f, group=0, frequency=0.01, scale=1.0, dense=False) for f in range(20)]
    for f in feats[:5]:
        f.label_shown, f.label_source = True, "manual"
    available = {f.id: [(jpeg(f.id + i), 0) for i in range(4)] for f in feats}
    per = np.mean([len(j) for v in available.values() for j, _ in v])
    # Room for roughly 5 x 3 + 15 x 1 thumbnails: the first two steps do not fit, the third does.
    monkeypatch.setattr(bundle, "CATALOG_BUDGET_BYTES", int(per * 33))
    step, tried = fit_ladder(feats, available, fixed_bytes=0)
    assert (step["shown"], step["other"], step["quality"]) == (3, 1, 60)
    assert len(tried) == 3 and tried[0]["shown_bytes"] > tried[2]["shown_bytes"]
    assert all(len(f.thumbs) == (3 if f.label_shown else 1) for f in feats)


def test_stub_catalog_check_cli():
    assert main(["bundle", "--check", str(stub_dir() / "FeatureCatalog")]) == 0


def test_interim_bundle_from_stub_end_to_end(tmp_path, classifier):
    """stats -> crops -> review build -> bundle --interim -> bundle --check on the stub set and generated images."""
    stub = stub_dir()
    images = tmp_path / "images"
    images.mkdir()
    for seed in range(4):
        for i, image in enumerate(generated_images(320, seed=seed)):
            to_pil(image).save(images / f"img{seed}{i}.jpg", quality=90)
    stats, crops = tmp_path / "stats", tmp_path / "crops"
    assert main(["stats", "--sae", str(stub), "--images", str(images), "--out", str(stats), "--device", "cpu",
                 "--workers", "0", "--batch-size", "8"]) == 0
    assert main(["crops", "--stats", str(stats), "--images", str(images), "--out", str(crops),
                 "--review-features", "5"]) == 0
    assert main(["review", "build", "--unlabelled", "--crops", str(crops), "--layer", "10",
                 "--out", str(tmp_path / "sheet" / "review-layer10.html")]) == 0
    html = (tmp_path / "sheet" / "review-layer10.html").read_text()
    sample = json.loads((crops / "review_sample.json").read_text())
    assert html.count('<section class="f"') == len(sample["features"]) > 0
    (tmp_path / "metrics.json").write_text(json.dumps({"ev": [0.1, 0.2, 0.3], "l0": 32, "dead": 0.2}))
    out = tmp_path / "FeatureCatalog"
    assert main(["bundle", "--interim", "--set", str(stub), "--stats", str(stats), "--crops", str(crops),
                 "--metrics", str(tmp_path / "metrics.json"), "--out", str(out)]) == 0
    catalog = json.loads((out / "catalog.json").read_text())
    assert catalog["interim"] is True and catalog["thumbTiers"] == {"shown": 4, "other": 2}
    assert all(f["labelSource"] == "none" for f in catalog["features"])
    assert main(["bundle", "--check", str(out)]) == 0


def test_rare_feature_frequency_never_rounds_to_dead(tmp_path, sae):
    feats = features()
    feats[7].frequency = 9.4e-8  # one patch in ~10M
    write(tmp_path, sae, feats)
    catalog = json.loads((tmp_path / "catalog.json").read_text())
    assert catalog["features"][7]["frequency"] > 0
    assert validate_bundle(tmp_path) == []
