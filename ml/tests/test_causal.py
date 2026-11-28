import json

import torch

from livescope_ml.ablation import ablate, causal_batch, matched_control, random_direction, top_mass_feature
from livescope_ml.causal import summarise
from livescope_ml.cli import main
from tests.stub_pipeline import stub_with_stats  # noqa: F401


def test_ablation_edits_only_patches_by_exact_column():
    residual = torch.randn(5 + 4, 3)
    column = torch.tensor([0.0, 2.0, 0.5, 0.0])
    direction = torch.tensor([1.0, 0.0, -1.0])
    edited = ablate(residual, column, direction)
    assert torch.equal(edited[:5], residual[:5])
    assert torch.allclose(edited[5:], residual[5:] - column[:, None] * direction)


def test_control_matching_rules():
    mass = torch.tensor([10.0, 6.0, 25.0, 12.0, 0.0, 9.0])
    count = torch.tensor([20.0, 15.0, 20.0, 5.0, 0.0, 21.0])
    dense = torch.tensor([False, False, False, False, False, True])
    # 1 qualifies (0.6x mass, 0.75x patches); 2 mass too big; 3 too few patches; 4 inactive; 5 dense
    assert matched_control(0, mass, count, dense) == 1
    assert matched_control(2, mass, count, dense) is None  # nothing within 0.5x-2x on both


def test_random_direction_fallback_keeps_length_and_coefficients():
    z = torch.zeros(4, 3)
    z[:, 0] = torch.tensor([3.0, 1.0, 0.0, 2.0])  # only feature 0 active -> no matched control
    decoder = torch.eye(3) * 2
    residual = torch.randn(9, 3)
    batch = causal_batch(residual, z, decoder, torch.zeros(3, dtype=torch.bool), seed=1)
    assert batch.feature == 0 and batch.control is None
    removed_f = residual[5:] - batch.residual[1, 5:]
    removed_g = residual[5:] - batch.residual[2, 5:]
    assert torch.allclose(removed_f.norm(dim=1), removed_g.norm(dim=1), atol=1e-5)
    assert torch.isclose(random_direction(decoder[0], 1).norm(), torch.tensor(2.0))
    assert top_mass_feature(z, torch.tensor([True, False, False])) != 0


def test_summary_known_answers():
    records = [
        {"drop_feature": 0.3, "drop_control": 0.0, "flip_feature": True, "flip_control": False, "control_kind": "matched",
         "control_mass": 5.0, "feature_mass": 10.0, "control_patches": 4, "feature_patches": 8, "class": 1},
        {"drop_feature": 0.1, "drop_control": 0.2, "flip_feature": False, "flip_control": False,
         "control_kind": "random_direction", "feature_mass": 4.0, "feature_patches": 2, "class": 0},
    ]
    s = summarise(records, ["a", "b"])
    assert s["control_available_rate"] == 0.5 and s["share_feature_beats_control"] == 0.5
    assert abs(s["margin"]["median"] - 0.1) < 1e-9 and s["flip_rate_feature"] == 0.5
    assert s["matched_mass_ratio"]["p50"] == 0.5 and s["examples"][0]["class_name"] == "b"
    assert s["pass"] is False


def test_causal_cli_on_stub(stub_with_stats, tmp_path):
    stub, images, stats = stub_with_stats
    out = tmp_path / "causal.json"
    assert main(["causal", "--sae", str(stub), "--stats", str(stats), "--images", str(images), "--out", str(out),
                 "--device", "cpu", "--workers", "0"]) == 0
    result = json.loads(out.read_text())
    assert result["summary"]["images"] == 16 and len(result["records"]) == 16
    assert {"control_available_rate", "drop_feature", "drop_control", "share_feature_beats_control", "examples",
            "matched_mass_ratio", "flip_rate_feature"} <= set(result["summary"])
