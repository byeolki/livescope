"""End-to-end CLI smoke on a tiny generated COCO-shaped folder: extract -> train -> eval (CPU)."""
import json

import pytest

from livescope_ml.cli import main
from livescope_ml.synthetic import generated_images, to_pil


@pytest.fixture(scope="module")
def coco_root(tmp_path_factory):
    root = tmp_path_factory.mktemp("coco-cli")
    for split, seed in (("train2017", 21), ("unlabeled2017", 22)):
        (root / split).mkdir()
        for i, image in enumerate(generated_images(256, seed=seed)):
            to_pil(image).save(root / split / f"{i:012d}.jpg", quality=90)
    return root


def test_extract_train_eval(coco_root, tmp_path, classifier):
    common = ["--coco", str(coco_root), "--device", "cpu", "--workers", "0", "--held-out-count", "2"]
    held_out = tmp_path / "held_out.npy"
    assert main(["extract", *common, "--out", str(held_out)]) == 0
    run = tmp_path / "run"
    assert main(["train", *common, "--out", str(run), "--tokens", "2048", "--batch-size", "256",
                 "--buffer-tokens", "512", "--norm-tokens", "512"]) == 0
    assert (run / "sae.safetensors").exists() and (run / "metrics.jsonl").exists()
    assert main(["eval", "--run", str(run), "--held-out", str(held_out), "--coco", str(coco_root),
                 "--held-out-count", "2", "--device", "cpu"]) == 0
    metrics = json.loads((run / "metrics.json").read_text())
    assert len(metrics["ev"]) == 3 and metrics["tokens"] == 2 * 256
    assert {"dead", "dead_group", "dense_fraction", "groups", "sc13"} <= set(metrics)
    assert metrics["sc13"]["images"] == 2


def test_export_trained_run(coco_root, tmp_path, classifier):
    import coremltools as ct

    from livescope_ml.checkpoint import sae_id

    run = tmp_path / "run"
    common = ["--coco", str(coco_root), "--device", "cpu", "--workers", "0", "--held-out-count", "2"]
    assert main(["train", *common, "--out", str(run), "--tokens", "1024", "--batch-size", "256",
                 "--buffer-tokens", "512", "--norm-tokens", "512"]) == 0
    out = tmp_path / "set"
    assert main(["export", "--sae", str(run), "--out", str(out)]) == 0
    sid = sae_id(run / "sae.safetensors")
    for name in ("LiveScopeEncoder", "LiveScopeTopK", "LiveScopeTail"):
        meta = ct.models.MLModel(str(out / f"{name}.mlpackage"), skip_model_load=True).user_defined_metadata
        assert meta["livescope.sae_id"] == sid
    assert (out / "sae.safetensors").exists()


def test_extract_from_image_folder(coco_root, tmp_path, classifier):
    import numpy as np

    out = tmp_path / "oi.npy"
    assert main(["extract", "--images", str(coco_root / "unlabeled2017"), "--limit", "3", "--out", str(out),
                 "--device", "cpu", "--workers", "0"]) == 0
    assert np.load(out).shape == (3 * 256, 384)
    assert main(["extract", "--coco", str(coco_root), "--images", str(coco_root), "--out", str(out)]) == 2


def test_train_two_layers_from_one_pass(coco_root, tmp_path, classifier):
    import torch

    from livescope_ml.checkpoint import load_sae

    out = tmp_path / "multi"
    assert main(["train", "--coco", str(coco_root), "--device", "cpu", "--workers", "0", "--held-out-count", "2",
                 "--layers", "10", "11", "--out", str(out), "--tokens", "1024", "--batch-size", "256",
                 "--buffer-tokens", "512", "--norm-tokens", "512"]) == 0
    a, b = load_sae(out / "L10"), load_sae(out / "L11")
    assert a.config.layer == 10 and b.config.layer == 11
    assert not torch.allclose(a.norm_mu, b.norm_mu)  # each SAE normalised on its own layer's tokens
    assert (out / "L10" / "metrics.jsonl").exists() and (out / "L11" / "tokens_since_fired.pt").exists()


def test_forward_layers_matches_single_layer_passes(classifier):
    import torch

    from livescope_ml.backbone import Backbone
    from livescope_ml.synthetic import generated_images

    images = generated_images()[:2]
    with torch.no_grad():
        r10, r11 = Backbone(classifier, 11).forward_layers(images, (10, 11))
        assert torch.equal(r10, Backbone(classifier, 10)(images))
        assert torch.equal(r11, Backbone(classifier, 11)(images))


def test_contract_update_keeps_encoder_and_tail_weights(coco_root, tmp_path, classifier):
    import hashlib
    import json

    import coremltools as ct

    from livescope_ml.config import CONTRACT_SLOTS, CONTRACT_VERSION

    run, out = tmp_path / "run", tmp_path / "set"
    common = ["--coco", str(coco_root), "--device", "cpu", "--workers", "0", "--held-out-count", "2"]
    assert main(["train", *common, "--out", str(run), "--tokens", "512", "--batch-size", "256",
                 "--buffer-tokens", "512", "--norm-tokens", "512"]) == 0
    assert main(["export", "--sae", str(run), "--out", str(out)]) == 0
    # Pretend the set was exported under contract 1.
    config = json.loads((out / "config.json").read_text())
    config["sae"]["slots"] = [8, 8, 16]
    (out / "config.json").write_text(json.dumps(config))

    def weights_hash(name):
        blob = next((out / f"{name}.mlpackage").rglob("weight.bin"))
        return hashlib.sha256(blob.read_bytes()).hexdigest()

    before = {n: weights_hash(n) for n in ("LiveScopeEncoder", "LiveScopeTail")}
    assert main(["export", "--contract-update", str(out)]) == 0
    assert {n: weights_hash(n) for n in before} == before
    for name in ("LiveScopeEncoder", "LiveScopeTopK", "LiveScopeTail"):
        meta = ct.models.MLModel(str(out / f"{name}.mlpackage"), skip_model_load=True).user_defined_metadata
        assert meta["livescope.contract"] == str(CONTRACT_VERSION)
        assert meta["livescope.slots"] == ",".join(map(str, CONTRACT_SLOTS))
    spec = ct.models.MLModel(str(out / "LiveScopeTopK.mlpackage"), skip_model_load=True).get_spec()
    shapes = {o.name: tuple(o.type.multiArrayType.shape) for o in spec.description.output}
    assert shapes["indices_g0"][-1] == CONTRACT_SLOTS[0] and shapes["values"][-1] == sum(CONTRACT_SLOTS)
