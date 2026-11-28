import pytest

from livescope_ml.synthetic import generated_images  # noqa: F401  (re-exported for tests)


@pytest.fixture(scope="session")
def classifier():
    from livescope_ml.backbone import load_classifier

    return load_classifier()
