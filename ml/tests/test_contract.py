"""Contract v1 checks on the exported stub set (docs/design/04-model-contract.md section 6)."""
import json

import coremltools as ct
import numpy as np
import pytest
import torch
from PIL import Image

from livescope_ml.backbone import N_PREFIX, Backbone
from livescope_ml.config import CONTRACT_SLOTS, CONTRACT_VERSION, SAEConfig
from livescope_ml.bundle import validate_bundle
from livescope_ml.checkpoint import load_sae
from livescope_ml.export.compute_plan import ane_preferred_share, int_concat_ops, op_placements
from livescope_ml.export.coreml import COMPUTE_UNITS, ENCODER_NAME, TAIL_NAME, TOPK_NAME, EncoderGraph
from livescope_ml.preprocess import app_view, to_tensor01
from livescope_ml.synthetic import generated_images, quantize_8bit, to_pil
from tests.stubset import stub_dir

FT = ct.proto.FeatureTypes_pb2.ArrayFeatureType
ROLES = {ENCODER_NAME: "encoder", TOPK_NAME: "topk", TAIL_NAME: "tail"}


@pytest.fixture(scope="module")
def stub():
    return stub_dir()


@pytest.fixture(scope="module")
def config(stub):
    return json.loads((stub / "config.json").read_text())["sae"]


@pytest.fixture(scope="module")
def models(stub):
    return {name: ct.models.MLModel(str(stub / f"{name}.mlpackage"), compute_units=COMPUTE_UNITS[name])
            for name in ROLES}


@pytest.fixture(scope="module")
def images():
    return quantize_8bit(generated_images(224, seed=5))[[0, 2, 3, 4]]


@pytest.fixture(scope="module")
def outputs(models, images):
    rows = []
    for image in images:
        enc = models[ENCODER_NAME].predict({"image": to_pil(image)})
        top = models[TOPK_NAME].predict({"z": enc["z"]})
        rows.append((enc, top))
    return rows


def io_shapes(model):
    spec = model.get_spec().description
    def describe(features):
        out = {}
        for f in features:
            if f.type.WhichOneof("Type") == "multiArrayType":
                out[f.name] = (tuple(f.type.multiArrayType.shape), FT.ArrayDataType.Name(f.type.multiArrayType.dataType))
            else:
                out[f.name] = ("image", f.type.imageType.width, f.type.imageType.height)
        return out
    return describe(spec.input), describe(spec.output)


def test_names_shapes_dtypes(models, config):
    n, d = 256, config["d_sae"]
    enc_in, enc_out = io_shapes(models[ENCODER_NAME])
    assert enc_in == {"image": ("image", 224, 224)}
    assert enc_out == {
        "z": ((1, n, d), "FLOAT16"), "featureMax": ((1, d), "FLOAT16"), "featureSum": ((1, d), "FLOAT16"),
        "featureCount": ((1, d), "FLOAT16"), "residual": ((1, N_PREFIX + n, 384), "FLOAT16"),
    }
    top_in, top_out = io_shapes(models[TOPK_NAME])
    assert top_in == {"z": ((1, n, d), "FLOAT16")}
    expected = {f"indices_g{g}": ((1, n, k), "INT32") for g, k in enumerate(CONTRACT_SLOTS)}
    expected["values"] = ((1, n, sum(CONTRACT_SLOTS)), "FLOAT16")
    assert top_out == expected
    tail_in, tail_out = io_shapes(models[TAIL_NAME])
    assert tail_in == {"residual": ((3, N_PREFIX + n, 384), "FLOAT16")}
    assert tail_out == {"logits": ((3, 1000), "FLOAT16")}


def test_metadata(models, stub, config):
    catalog = json.loads((stub / "FeatureCatalog" / "catalog.json").read_text())
    ids = set()
    for name, role in ROLES.items():
        meta = models[name].user_defined_metadata
        assert meta["livescope.contract"] == str(CONTRACT_VERSION)
        assert meta["livescope.role"] == role
        assert meta["livescope.backbone"] == "dinov2_vits14_reg"
        assert meta["livescope.layer"] == str(config["layer"])
        assert meta["livescope.input_size"] == "224"
        assert meta["livescope.groups"] == "512,2048,8192"
        assert meta["livescope.slots"] == ",".join(map(str, CONTRACT_SLOTS))
        assert meta["livescope.git"]
        ids.add(meta["livescope.sae_id"])
    assert ids == {catalog["saeId"]}


def test_slot_ordering_and_group_local_ids(outputs):
    for enc, top in outputs:
        z = enc["z"][0].astype(np.float32)
        values = top["values"][0].astype(np.float32)
        bounds = np.cumsum((0, *CONTRACT_SLOTS))
        layout = [(s, e, bounds[g], bounds[g + 1]) for g, (s, e) in enumerate(SAEConfig().group_ranges)]
        for g, (start, end, lo, hi) in enumerate(layout):
            idx = top[f"indices_g{g}"][0]
            assert idx.dtype == np.int32 and idx.min() >= 0 and idx.max() < end - start
            v = values[:, lo:hi]
            assert np.all(np.diff(v, axis=1) <= 0), f"group {g} slots not sorted descending"
            gathered = np.take_along_axis(z[:, start:end], idx.astype(np.int64), axis=1)
            nonzero = v > 0
            assert np.allclose(gathered[nonzero], v[nonzero], rtol=1e-3, atol=1e-3)
            # Every non-empty slot holds one of the group's largest activations.
            assert np.all(v[:, 0] == z[:, start:end].max(axis=1))


def test_feature_reductions_match_z_and_pytorch(classifier, stub, outputs, images):
    sae = load_sae(stub)
    graph = EncoderGraph(Backbone(classifier, sae.config.layer), sae).eval()
    with torch.no_grad():
        torch_z = graph(images)[0].numpy()
    for i, (enc, _) in enumerate(outputs):
        z = enc["z"][0].astype(np.float32)
        count, total = enc["featureCount"][0], enc["featureSum"][0].astype(np.float32)
        assert np.array_equal(count, (z > 0).sum(0).astype(np.float16)), "featureCount must equal the active-patch count"
        assert np.allclose(total, z.sum(0), rtol=2e-2, atol=0.5)
        assert np.array_equal(enc["featureMax"][0], z.max(0).astype(np.float16))
        # fp16 vs fp32 differs only for activations sitting at the threshold, so most counts agree exactly.
        torch_count = (torch_z[i] > 0).sum(0)
        assert np.mean(np.abs(count - torch_count) <= 1) > 0.99
        active = torch_count > 0
        rel = np.abs(total[active] - torch_z[i].sum(0)[active]) / torch_z[i].sum(0)[active]
        assert np.median(rel) < 0.02


def test_compute_plan_rules(stub):
    encoder = op_placements(stub / f"{ENCODER_NAME}.mlpackage", COMPUTE_UNITS[ENCODER_NAME])
    assert ane_preferred_share(encoder) >= 0.95, ane_preferred_share(encoder)
    topk = op_placements(stub / f"{TOPK_NAME}.mlpackage", COMPUTE_UNITS[TOPK_NAME])
    assert topk and all(p.preferred == "CPU" for p in topk)
    tail = op_placements(stub / f"{TAIL_NAME}.mlpackage", COMPUTE_UNITS[TAIL_NAME])
    assert ane_preferred_share(tail) >= 0.95
    for name in ROLES:
        assert int_concat_ops(stub / f"{name}.mlpackage") == [], f"{name} concatenates integer tensors"


def test_stub_catalog_is_valid(stub):
    assert validate_bundle(stub / "FeatureCatalog") == []


def test_fixture_frame_residual_and_channel_swap(models, stub):
    fixtures = stub / "fixtures"
    if not (fixtures / "frame.json").exists():
        pytest.skip(f"{stub} has no fixture frame (only stub sets carry one)")
    meta = json.loads((fixtures / "frame.json").read_text())
    expected = np.load(fixtures / "frame-residual.npy")
    frame = Image.open(fixtures / "frame.jpg")
    assert frame.size == (1280, 720) and expected.shape == (8, 384)

    def cosines(image):
        residual = models[ENCODER_NAME].predict({"image": image})["residual"][0, meta["tokenRows"]].astype(np.float32)
        return (residual * expected).sum(1) / (np.linalg.norm(residual, axis=1) * np.linalg.norm(expected, axis=1))

    view = app_view(frame)
    assert cosines(view).min() >= 0.99
    swapped = Image.fromarray(np.asarray(view)[:, :, ::-1].copy(), "RGB")
    assert cosines(swapped).min() < 0.99
    assert to_tensor01(view).shape == (3, 224, 224)
