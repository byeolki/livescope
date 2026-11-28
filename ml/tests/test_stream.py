import numpy as np
import pytest
import torch

from livescope_ml.backbone import Backbone
from livescope_ml.data.coco import list_coco
from livescope_ml.extract import extract_patch_tokens
from livescope_ml.checkpoint import fit_normalisation
from livescope_ml.config import SAEConfig
from livescope_ml.sae import MatryoshkaBatchTopKSAE
from livescope_ml.stream import StreamConfig, activation_stream, collect_tokens
from livescope_ml.synthetic import generated_images, to_pil

CPU = torch.device("cpu")
CONFIG = StreamConfig(buffer_tokens=512, batch_tokens=128, patches_per_view=128, views_per_forward=4, workers=0, seed=3)


@pytest.fixture(scope="module")
def coco_root(tmp_path_factory):
    root = tmp_path_factory.mktemp("coco")
    images = generated_images(320, seed=11)
    for split, sl in (("train2017", slice(0, 6)), ("unlabeled2017", slice(6, 8))):
        (root / split).mkdir()
        for i, image in enumerate(images[sl]):
            to_pil(image).save(root / split / f"{split}_{i:03d}.jpg", quality=95)
    return root


@pytest.fixture(scope="module")
def backbone(classifier):
    return Backbone(classifier, 10)


def test_listing_holds_out_by_seeded_hash(coco_root):
    a = list_coco(coco_root, seed=0, held_out_count=2)
    b = list_coco(coco_root, seed=0, held_out_count=2)
    assert a == b and len(a.held_out) == 2 and len(a.train) == 6
    assert not set(a.held_out) & set(a.train)
    assert all(p.parent.name == "train2017" for p in a.held_out)


def test_stream_shapes_determinism_and_no_repeats(coco_root, backbone):
    paths = sorted(p for split in ("train2017", "unlabeled2017") for p in (coco_root / split).glob("*.jpg"))
    assert len(paths) == 8

    def run(n_batches):
        buffer = activation_stream(backbone, paths, CONFIG, CPU)
        return [buffer.next_batch() for _ in range(n_batches)], buffer

    cycle = CONFIG.buffer_tokens // CONFIG.batch_tokens
    first, buffer = run(2 * cycle)
    tokens, ids = first[0]
    assert tokens.shape == (128, 384) and tokens.dtype == torch.float32 and ids.shape == (128,)

    for c in range(2):
        cycle_ids = torch.cat([ids for _, ids in first[c * cycle:(c + 1) * cycle]])
        assert cycle_ids.unique().numel() == cycle_ids.numel(), "a token was served twice in one fill cycle"
    all_ids = torch.cat([ids for _, ids in first])
    assert all_ids.unique().numel() == all_ids.numel()

    second, _ = run(2 * cycle)
    for (t1, i1), (t2, i2) in zip(first, second):
        assert torch.equal(i1, i2) and torch.allclose(t1, t2)

    patches = all_ids & 0xFFFF
    assert patches.max() < 256


def test_extract_eval_set_shapes(coco_root, backbone):
    paths = sorted((coco_root / "train2017").glob("*.jpg"))[:2]
    tokens = extract_patch_tokens(backbone, paths, CPU, batch_size=2, workers=0)
    assert tokens.shape == (2 * 256, 384) and tokens.dtype == np.float16


def test_normalisation_fit_gives_mean_norm_sqrt_d(coco_root, backbone):
    paths = sorted((coco_root / "train2017").glob("*.jpg"))
    tokens = collect_tokens(activation_stream(backbone, paths, CONFIG, CPU), 384)
    sae = MatryoshkaBatchTopKSAE(SAEConfig())
    fit_normalisation(sae, tokens)
    norms = sae.normalize(tokens).norm(dim=1)
    assert abs(norms.mean().item() - 384 ** 0.5) < 1e-3
