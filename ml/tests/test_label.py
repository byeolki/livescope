import json

import numpy as np
import pytest
from PIL import Image

from livescope_ml.label.grids import label_grid, outline_mask, scoring_grid
from livescope_ml.label.score import (POSITIVE_RANKS, balanced_accuracy, build_trials, confidence,
                                      easy_sampler_from_pool, label_shown)
from livescope_ml.label.vlm import (RETRY_REMINDER, Request, generate_with_retry, label_prompt, parse_label,
                                    parse_matches)


class FakeVLM:
    """Replies from a script: a dict id -> list of replies, consumed one per call."""

    def __init__(self, script):
        self.script = {k: list(v) for k, v in script.items()}
        self.prompts = []

    def generate(self, requests):
        self.prompts.append([r.prompt for r in requests])
        return {r.id: self.script[r.id].pop(0) for r in requests}


def test_label_prompt_is_verbatim_with_optional_full_image_sentence():
    with_full, without = label_prompt(True), label_prompt(False)
    assert "The second image shows 4 whole photos" in with_full and "second image" not in without
    assert without.startswith("You are labelling one feature of a vision model.")
    assert without.endswith('"consistency": <1-5, how many crops clearly share it: 1 = none, 5 = all>}')


@pytest.mark.parametrize("text,expected", [
    ('{"label": "Dog Fur", "consistency": 4}', ("dog fur", 4)),
    ('```json\n{"label": "brick wall", "consistency": 5}\n```', ("brick wall", 5)),
    ('Sure! {"label": "x", "consistency": 3}', None),
    ('{"label": "a very long label phrase here", "consistency": 3}', None),
    ('{"label": "grass", "consistency": 7}', None),
    ('{"label": "grass", "consistency": true}', None),
    ('{"label": "grass"}', None),
])
def test_parse_label_is_strict(text, expected):
    assert parse_label(text) == expected


def test_parse_matches():
    assert parse_matches('{"matches": [1, 5, 16]}') == {1, 5, 16}
    assert parse_matches('{"matches": []}') == set()
    assert parse_matches('{"matches": [0, 3]}') is None
    assert parse_matches('{"matches": "1,2"}') is None


def test_retry_once_with_reminder_then_fail():
    vlm = FakeVLM({"a": ['{"label": "cat", "consistency": 5}'], "b": ["no json", '{"label": "car", "consistency": 3}'],
                   "c": ["nope", "still nope"]})
    reqs = [Request(i, ("x.jpg",), "P", 48) for i in "abc"]
    result = generate_with_retry(vlm, reqs, parse_label)
    assert result.parsed == {"a": ("cat", 5), "b": ("car", 3)}
    assert result.failed == ["c"] and result.retried == 2
    assert vlm.prompts[1] == ["P" + RETRY_REMINDER] * 2 and len(vlm.prompts) == 2
    assert result.raw["c"] == ["nope", "still nope"]


def test_trials_use_disjoint_positive_halves_and_same_group_hard_negatives():
    pool = {f"img{i}": [{1, 2}] * 4 for i in range(10)}
    trials = build_trials(7, same_group_features=list(range(0, 20)), easy_sampler=easy_sampler_from_pool(pool), seed=3)
    assert len(trials) == 2
    pos = [[c.rank for c, p in zip(t.cells, t.is_positive) if p] for t in trials]
    assert len(pos[0]) == len(pos[1]) == 8 and not set(pos[0]) & set(pos[1])
    assert set(pos[0]) | set(pos[1]) == set(POSITIVE_RANKS)
    hard = [c.feature for t in trials for c in t.cells if c.kind == "top" and c.feature != 7]
    assert len(hard) == 8 and len(set(hard)) == 8 and 7 not in hard and all(0 <= h < 20 for h in hard)
    easy = [c for t in trials for c in t.cells if c.kind == "patch"]
    assert len(easy) == 8 and len({(c.image_id, c.patch) for c in easy}) == 8
    assert trials == build_trials(7, list(range(20)), easy_sampler_from_pool(pool), seed=3)  # deterministic


def test_easy_negatives_avoid_patches_where_the_feature_is_active():
    pool = {"a": [{5}, {5}, set(), {5}], "b": [{5}, {1}, {5}, {5}]}
    picks = easy_sampler_from_pool(pool)(5, np.random.default_rng(0), 2)
    assert sorted(picks) == [("a", 2), ("b", 1)]


def test_grid_maths_on_the_one_in_32_grid():
    truth = [True] * 8 + [False] * 8
    perfect = balanced_accuracy(set(range(1, 9)), truth)
    assert perfect == 1.0 and balanced_accuracy(set(), truth) == 0.5
    one_miss = balanced_accuracy(set(range(1, 8)), truth)  # TPR 7/8, TNR 1
    assert one_miss == 15 / 16
    conf = confidence([perfect, one_miss])
    assert conf == 31 / 32 and (conf * 32).is_integer()
    assert confidence([1.0, None]) is None
    assert label_shown(0.75, 3) and not label_shown(0.71875, 5) and not label_shown(0.9, 2)


def test_grids_sizes_and_numbered_cells_follow_the_order():
    crops = [Image.new("RGB", (128, 128), (i * 15, 255 - i * 15, 100)) for i in range(16)]
    assert label_grid(crops[:12]).size == (512, 384)
    grid = np.asarray(scoring_grid(crops))
    assert grid.shape == (512, 512, 3)
    for i in range(16):
        r, c = divmod(i, 4)
        # The crop colour fills the cell away from the number box ...
        assert tuple(grid[r * 128 + 100, c * 128 + 100]) == (i * 15, 255 - i * 15, 100)
        # ... and the number box in the top-left corner holds dark text pixels.
        box = grid[r * 128:r * 128 + 22, c * 128:c * 128 + 30]
        assert (box.sum(-1) < 200).any()
    active = np.zeros((16, 16), dtype=bool)
    active[4:8, 4:8] = True
    outlined = np.asarray(outline_mask(Image.new("RGB", (224, 224), (0, 0, 0)), active))
    red = (outlined[..., 0] > 200) & (outlined[..., 1] < 60)
    assert red[64, 64:128].all() and not red[0:60].any()


def test_marker_labels_are_detected():
    from livescope_ml.label.vlm import describes_marker

    for text in ("red square marker", "red box outline", "small red square", "box outline"):
        assert describes_marker(text)
    for text in ("red apple", "red brick wall", "square tile", "zipper pull tab"):
        assert not describes_marker(text)


def test_relabel_pass_replaces_marker_labels(tmp_path):
    from livescope_ml.label.pipeline import relabel_marker_features
    from livescope_ml.label.vlm import MARKER_NOTE

    (tmp_path / "grids").mkdir()
    for f in (1, 2, 3):
        Image.new("RGB", (8, 8)).save(tmp_path / "grids" / f"label-{f:05d}.jpg")
    labels = {"1": {"label": "red square marker", "consistency": 5}, "2": {"label": "dog fur", "consistency": 4},
              "3": {"label": "red box outline", "consistency": 5}}
    (tmp_path / "labels.json").write_text(json.dumps({"summary": {}, "labels": labels}))
    vlm = FakeVLM({"label-1": ['{"label": "bike wheel", "consistency": 4}'],
                   "label-3": ['{"label": "red square box", "consistency": 5}']})
    result = relabel_marker_features(vlm, np.zeros(4, dtype=int), tmp_path)
    assert result["features"] == [1, 3] and all(p.endswith(MARKER_NOTE) for p in vlm.prompts[0])
    updated = json.loads((tmp_path / "labels.json").read_text())["labels"]
    assert updated["1"]["label"] == "bike wheel" and updated["1"]["relabelled"]
    assert updated["2"]["label"] == "dog fur"
    assert updated["3"]["label"] == ""  # still described the marker: no label
