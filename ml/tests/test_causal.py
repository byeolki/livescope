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


class LinearTail(torch.nn.Module):
    """logits = mean of patch tokens @ W; 2 classes, d = 3, so gradients are known in closed form."""

    def __init__(self):
        super().__init__()
        self.w = torch.tensor([[1.0, -1.0], [0.0, 0.0], [0.0, 0.0]])

    def forward(self, x):
        return x[:, 5:].mean(1) @ self.w


def attribution_case():
    n = 4
    residual = torch.zeros(5 + n, 3)
    residual[5:, 0] = 1.0  # class 0 wins
    decoder = torch.tensor([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0], [-1.0, 0.0, 0.0]])
    z = torch.zeros(n, 4)
    z[:, 0] = 0.5   # aligned with class 0: real effect, small mass
    z[:, 1] = 3.0   # orthogonal to the head: no effect, largest mass
    z[:2, 2] = 1.0  # orthogonal too
    z[:, 3] = 0.1   # anti-aligned: removing it raises p_c
    return residual, z, decoder


def test_attribution_matches_closed_form_and_first_order_drop():
    from livescope_ml.causal import class_attribution

    residual, z, decoder = attribution_case()
    c, p, attribution = class_attribution(LinearTail(), residual, z, decoder)
    assert c == 0
    # p_c = sigmoid(l0 - l1) with l0 - l1 = 2 * mean(x[:, 0]); d p_c / d x_p = p(1-p) * 2 / n * e0
    grad_scale = p * (1 - p) * 2 / 4
    expected = torch.tensor([0.5 * 4 * grad_scale, 0.0, 0.0, -0.1 * 4 * grad_scale])
    assert torch.allclose(attribution, expected, atol=1e-6)
    # first-order check against the exact ablation of feature 0
    ablated = residual.clone()
    ablated[5:] -= z[:, :1] * decoder[0]
    p_ablated = torch.softmax(LinearTail()(ablated.unsqueeze(0)), -1)[0, 0]
    assert 0 < p - float(p_ablated) and abs((p - float(p_ablated)) - float(attribution[0])) < 0.05


def test_rules_pick_different_features():
    from livescope_ml.causal import image_causal_record

    residual, z, decoder = attribution_case()
    dense = torch.tensor([False, False, False, False])
    new = image_causal_record(LinearTail(), residual, z, decoder, dense, seed=0, rule="attribution")
    old = image_causal_record(LinearTail(), residual, z, decoder, dense, seed=0, rule="top-mass")
    assert new["feature"] == 0 and new["rule"] == "attribution" and new["drop_feature"] > 0
    assert old["feature"] == 1 and abs(old["drop_feature"]) < 1e-6
    assert new["attribution_rank_of_top_mass"] == 1  # only feature 0 attributes more than the top-mass one
    dense0 = torch.tensor([True, False, False, False])
    assert image_causal_record(LinearTail(), residual, z, decoder, dense0, seed=0)["feature"] != 0


def test_sc9b_demo_and_related_paths_with_fake_judge():
    from livescope_ml.causal import demo_feature_records, judge_pairs, parse_related, related_record, summarise

    residual, z, decoder = attribution_case()
    dense = torch.zeros(4, dtype=torch.bool)
    demo = demo_feature_records(LinearTail(), residual, z, decoder, dense, features=[0, 2, 7 % 4], seed=1)
    assert [r["feature"] for r in demo] == [0, 2, 3]
    shown = torch.tensor([True, True, True, False])
    labels = {0: "dog fur", 1: "sky", 2: "grass"}
    rec = related_record(LinearTail(), residual, z, decoder, dense, shown, lambda f: labels.get(f) == "dog fur", seed=2)
    assert rec is not None and rec["feature"] == 0 and rec["control"] in (1, 2)
    assert related_record(LinearTail(), residual, z, decoder, dense, shown, lambda f: False, seed=2) is None
    assert summarise([rec], ["a", "b"], target_share=0.7, require_margin=False)["images"] == 1

    assert parse_related('{"related": true}') is True and parse_related('{"related": "yes"}') is None

    class FakeJudge:
        def generate(self, requests):
            return {r.id: '{"related": %s}' % ("true" if "dog" in r.prompt else "false") for r in requests}

    verdicts = judge_pairs(FakeJudge(), [("dog fur", "golden retriever"), ("sky", "golden retriever"),
                                         ("dog fur", "golden retriever")])
    assert verdicts == {("dog fur", "golden retriever"): True, ("sky", "golden retriever"): False}


def test_causal_cli_sc9b_paths_on_stub(stub_with_stats, tmp_path, monkeypatch):
    from livescope_ml.label.vlm import SubprocessVLM

    stub, images, stats = stub_with_stats
    labels_dir = tmp_path / "labels"
    labels_dir.mkdir()
    feature_ids = range(0, 8192, 3)
    labels = {str(f): {"label": "thing a" if f % 2 else "thing b", "consistency": 5} for f in feature_ids}
    scores = {str(f): {"trials": [1.0, 1.0], "confidence": 1.0} for f in feature_ids}
    (labels_dir / "labels.json").write_text(json.dumps({"labels": labels}))
    (labels_dir / "scores.json").write_text(json.dumps({"scores": scores}))
    demo = tmp_path / "demo.json"
    demo.write_text(json.dumps(list(range(0, 8192, 97))))

    def judge(self, requests):
        return {r.id: '{"related": %s}' % ("true" if '"thing a"' in r.prompt else "false") for r in requests}

    monkeypatch.setattr(SubprocessVLM, "generate", judge)
    out = tmp_path / "causal.json"
    assert main(["causal", "--sae", str(stub), "--stats", str(stats), "--images", str(images), "--out", str(out),
                 "--device", "cpu", "--workers", "0", "--demo-features", str(demo), "--sc9b-labels", str(labels_dir),
                 "--judge-vllm-python", "x", "--judge-model", "m"]) == 0
    result = json.loads(out.read_text())
    assert result["summary"]["rule"] == "attribution" and "caveat" in result["summary"]
    assert result["sc9b_demo"]["summary"]["images"] > 0
    related = result["sc9b_related"]["summary"]
    assert related["judged_pairs"] == 2 * related["related_pairs"] > 0  # every class judged against both labels
    assert related["images"] + related["skipped_images"] == 16
