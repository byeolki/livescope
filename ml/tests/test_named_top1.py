"""Named top-1 on the committed owner fixtures (ADR-040); skips with the visible reason until they exist."""
import pytest
import torch
from PIL import Image

from livescope_ml.backbone import normalize
from livescope_ml.bundle import NO_OWNER_FIXTURES, named_top1_failures, owner_fixtures
from livescope_ml.cli import OWNER_PHOTOS
from livescope_ml.data.synsets import display_names
from livescope_ml.preprocess import app_view, to_tensor01
from tests.stubset import stub_dir

FIXTURES = owner_fixtures(OWNER_PHOTOS)
pytestmark = pytest.mark.skipif(not FIXTURES, reason=NO_OWNER_FIXTURES)


def test_pytorch_named_top1(classifier):
    classes = display_names()
    for photo, expected in FIXTURES:
        view = to_tensor01(app_view(Image.open(photo))).unsqueeze(0)
        with torch.no_grad():
            got = classes[int(classifier(normalize(view)).argmax())]
        assert got == expected, photo.name


def test_coreml_named_top1_on_stub():
    assert named_top1_failures(stub_dir(), FIXTURES) == []
