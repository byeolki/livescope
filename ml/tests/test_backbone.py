import pytest
import torch

from livescope_ml.backbone import N_PREFIX, Backbone, Stem, Tail, normalize, split_tokens
from livescope_ml.synthetic import generated_images


@pytest.mark.parametrize("size", [224, 196])
def test_stem_matches_dinov2_token_assembly(classifier, size):
    images = generated_images(size)[:2]
    with torch.no_grad():
        expected = classifier.backbone.prepare_tokens_with_masks(normalize(images))
        actual = Stem(classifier.backbone, size)(images)
    assert actual.shape == (2, N_PREFIX + (size // 14) ** 2, 384)
    assert (actual - expected).abs().max().item() == 0.0


@pytest.mark.parametrize("layer", [9, 10, 11])
def test_truncated_plus_tail_equals_hub_classifier(classifier, layer):
    images = generated_images()[:2]
    with torch.no_grad():
        expected = classifier(normalize(images))
        residual = Backbone(classifier, layer)(images)
        actual = Tail(classifier, layer)(residual)
    assert residual.shape == (2, 261, 384)
    assert (actual - expected).abs().max().item() < 1e-4


def test_split_tokens_shapes():
    x = torch.randn(2, 261, 384)
    cls, registers, patches = split_tokens(x)
    assert cls.shape == (2, 384) and registers.shape == (2, 4, 384) and patches.shape == (2, 256, 384)
