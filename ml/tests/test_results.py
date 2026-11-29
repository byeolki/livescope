import json

import pytest

from livescope_ml.cli import main

pytest.importorskip("matplotlib")


def fake_set(root, layer, seed):
    root.mkdir()
    group = [{"slots": s, "l0": 1.0, "active_p50": 1.0, "active_p95": 2.0, "active_max": 3, "overflow_patch_share": 0.1,
              "overflow_mass_share": 0.05} for s in (26, 15, 7)]
    metrics = {"ev": [0.6, 0.7, 0.8 + seed / 100], "l0": 32.0, "dead": 0.0, "dense_fraction": 0.002,
               "sc13": {"top1_agreement": 0.8}, "groups": group}
    files = {
        "metrics.json": metrics, "metrics-openimages.json": metrics, "metrics-oi-causal-contract2.json": metrics,
        "parity.json": {"patch_cos_mean": 0.9999, "patch_cos_min": 0.996, "top10_overlap_mean": 0.98,
                        "tail_rows_agree": 24, "tail_rows": 24,
                        "compute_plan": {"LiveScopeEncoder": {"ane_preferred_share": 0.993}},
                        "latency_mac": {"encoder_plus_topk": {"p50_ms": 5.0, "p95_ms": 6.0},
                                        "tail_batch3": {"p50_ms": 1.0, "p95_ms": 1.2}, "note": "mac"}},
        "zoom.json": {"summary": {"map_change_median": 0.6, "fine_only_coverage_median": 0.2,
                                  "top5_jaccard_median": 0.4, "pass": True}},
        "config.json": {"sae": {"layer": layer}, "train_seconds": 1900.0},
    }
    for rule_file, drop_f in (("causal.json", 0.15), ("causal-topmass-mac.json", 0.02)):
        records = [{"drop_feature": drop_f + i / 1000, "drop_control": 0.001} for i in range(20)]
        files[rule_file] = {"records": records, "summary": {
            "share_feature_beats_control": 0.98, "margin": {"median": drop_f}, "drop_feature": {"median": drop_f},
            "drop_control": {"median": 0.001}, "flip_rate_feature": 0.4, "flip_rate_control": 0.1,
            "control_available_rate": 0.9, "images": 20, "pass": drop_f > 0.05}}
    for name, content in files.items():
        (root / name).write_text(json.dumps(content))
    (root / "labels").mkdir()
    (root / "labels" / "labels.json").write_text(json.dumps({"labels": {
        "1": {"label": "dog nose", "consistency": 5}, "2": {"label": "", "consistency": None},
        "3": {"label": "sky", "consistency": 2}}}))
    (root / "labels" / "scores.json").write_text(json.dumps({"scores": {
        "1": {"confidence": 0.8125}, "3": {"confidence": 0.9}}}))
    (root / "FeatureCatalog").mkdir()
    (root / "FeatureCatalog" / "catalog.json").write_text(json.dumps({"features": [
        {"frequency": 0.001 * (i + 1), "labelShown": i == 1} for i in range(50)] + [{"frequency": 0, "labelShown": False}]}))


def test_results_writes_numbers_markdown_and_figures(tmp_path):
    fake_set(tmp_path / "aaaaaaaaaaaa", 11, 3)
    fake_set(tmp_path / "bbbbbbbbbbbb", 10, 1)
    project = tmp_path / "project.json"
    project.write_text(json.dumps({"ios_release_app_size_mb": {"value": 94.2, "source": "report"}}))
    out = tmp_path / "results"
    assert main(["results", "--set", f"11={tmp_path / 'aaaaaaaaaaaa'}", "--set", f"10={tmp_path / 'bbbbbbbbbbbb'}",
                 "--project", str(project), "--out", str(out)]) == 0
    numbers = json.loads((out / "numbers.json").read_text())
    layer11 = numbers["layers"]["aaaaaaaaaaaa"]
    assert layer11["sc4"]["value"]["ev_coco_heldout"][2] == pytest.approx(0.83)
    assert layer11["labelling"]["value"]["shown_at_threshold"] == {"0.6875": 1, "0.75": 1, "0.8125": 1}
    assert layer11["sc9_attribution_rule"]["source"] == "artifacts/aaaaaaaaaaaa/causal.json"
    assert sorted(p.name for p in (out / "figures").glob("*.png")) == [
        "ev-per-level.png", "feature-frequency.png", "sc9-drop-distribution.png"]
    text = (out / "results.md").read_text()
    assert "layer 11 (`aaaaaaaaaaaa`)" in text and "94.2" in text
