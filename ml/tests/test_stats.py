import numpy as np
import pyarrow.parquet as pq
import torch

from livescope_ml.stats import StatsAccumulator, write_stats


def test_known_answers_counts_top_examples_one_per_image(tmp_path):
    acc = StatsAccumulator(d_sae=3, top=2, reservoir=8)
    # 2 images x 3 patches x 3 features
    z = torch.tensor([[[1., 0, 0], [3., 0, 0], [0., 0, 2]],
                      [[2., 0, 0], [0., 0, 0], [0., 0, 0]]])
    acc.add(z, torch.tensor([0, 1]))
    assert acc.active_patches.tolist() == [3, 0, 1]
    assert acc.image_count.tolist() == [2, 0, 1]
    assert acc.max.tolist() == [3, 0, 2]
    # feature 0: image 0 best patch 1 (3.0), image 1 patch 0 (2.0); one entry per image
    assert acc.top_value[0].tolist() == [3, 2] and acc.top_image[0].tolist() == [0, 1]
    assert acc.top_patch[0].tolist() == [1, 0]
    assert acc.top_image[1].tolist() == [-1, -1]

    images = [type("I", (), {"image_id": n})() for n in ("a", "b")]
    stats_path, examples_path = write_stats(acc, images, (1, 2, 3), tmp_path, "0" * 12)
    stats = pq.read_table(stats_path).to_pydict()
    assert stats["group"] == [0, 1, 2] and np.isclose(stats["frequency"][0], 3 / 6)
    examples = pq.read_table(examples_path).to_pydict()
    assert examples["image_id"][:2] == ["a", "b"] and examples["feature"][:2] == [0, 0]


def test_reservoir_p99_scale_close_to_exact():
    acc = StatsAccumulator(d_sae=2, top=4, reservoir=4096, seed=1)
    gen = torch.Generator().manual_seed(0)
    values = []
    for i in range(40):
        z = torch.zeros(1, 256, 2)
        v = torch.rand(256, generator=gen) * 10
        z[0, :, 0] = v
        values.append(v)
        acc.add(z, torch.tensor([i]))
    exact = np.percentile(torch.cat(values).numpy(), 99)
    assert abs(acc.scale()[0] - exact) < 0.15 and acc.scale()[1] == 0
    assert acc.seen[0] == 40 * 256
