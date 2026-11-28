"""Parity gate on the exported stub set (Core ML fp16 vs PyTorch fp32)."""
import pytest

from livescope_ml.export.parity import parity_passes, run_parity
from tests.stubset import stub_dir


@pytest.fixture(scope="module")
def summary(classifier):
    return run_parity(stub_dir(), classifier, measure_latency=True)


def test_parity_gates(summary):
    assert parity_passes(summary) == [], summary
    assert summary["tail_rows"] == 24
    assert summary["patch_cos_min"] > 0.98


def test_latency_reported(summary):
    latency = summary["latency_mac"]
    for key in ("encoder", "topk", "encoder_plus_topk", "tail_batch3"):
        assert latency[key]["p50_ms"] > 0
