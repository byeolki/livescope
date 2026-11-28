"""Shared fixture: stub set + generated images + their stats, for causal/zoom/demo-image CLI tests."""
import pytest

from livescope_ml.cli import main
from livescope_ml.synthetic import generated_images, to_pil
from tests.stubset import stub_dir


@pytest.fixture(scope="session")
def stub_with_stats(tmp_path_factory, classifier):
    stub = stub_dir()
    root = tmp_path_factory.mktemp("stub-stats")
    images = root / "images"
    images.mkdir()
    for seed in range(2):
        for i, image in enumerate(generated_images(300, seed=seed)):
            to_pil(image).save(images / f"g{seed}{i}.jpg", quality=90)
    stats = root / "stats"
    assert main(["stats", "--sae", str(stub), "--images", str(images), "--out", str(stats), "--device", "cpu",
                 "--workers", "0", "--batch-size", "8"]) == 0
    return stub, images, stats
