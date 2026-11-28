import numpy as np
import torch

from livescope_ml.backbone import Backbone, Tail
from livescope_ml.config import SAEConfig
from livescope_ml.evaluate import (Accumulator, classifier_agreement, dead_mask, group_active_counts,
                                   mass_outside_slots)
from livescope_ml.synthetic import generated_images

TINY = SAEConfig(d_in=4, d_sae=8, groups=(2, 4, 8), slots=(1, 1, 2), k=2)


def known_z():
    # token 0: G0 {0:3, 1:1} (2 active, 1 slot), G1 {2:2}, G2 {4:1, 5:1, 6:1}
    # token 1: G0 {0:2}, G1 none, G2 {7:4}
    return torch.tensor([[3., 1, 2, 0, 1, 1, 1, 0],
                         [2., 0, 0, 0, 0, 0, 0, 4]])


def test_group_counts_and_overflow_known_answers():
    z = known_z()
    assert group_active_counts(z, TINY).tolist() == [[2, 1, 3], [1, 0, 1]]
    total, outside = mass_outside_slots(z, TINY)
    assert total.tolist() == [6, 2, 7]
    assert outside.tolist() == [1, 0, 1]  # G0 loses the 1, G2 keeps two of three 1s


def test_accumulator_summary_known_answers():
    z = known_z()
    x = torch.tensor([[1., 0, 0, 0], [-1., 0, 0, 0]])
    perfect, zero = x.clone(), torch.zeros_like(x)
    acc = Accumulator(TINY)
    acc.add(x, z, [zero, x * 0.5, perfect])
    s = acc.summary()
    assert np.allclose(s["ev"], [0.0, 0.75, 1.0])
    assert s["l0"] == 4.0
    g0, g1, g2 = s["groups"]
    assert g0["overflow_patch_share"] == 0.5 and np.isclose(g0["overflow_mass_share"], 1 / 6)
    assert g1["overflow_patch_share"] == 0.0 and g1["active_max"] == 1
    assert np.isclose(g2["overflow_mass_share"], 1 / 7) and g2["active_p50"] == 2.0
    # features 0, 4, 5, 6, 7 ... fire on >15% of tokens; 3 never fires
    assert np.isclose(s["dense_fraction"], 7 / 8) and np.isclose(s["never_fired_fraction"], 1 / 8)


def test_dead_needs_both_training_window_and_held_out_silence():
    since = torch.tensor([20_000_000, 20_000_000, 5, 5])
    counts = torch.tensor([0, 3, 0, 3])
    assert dead_mask(since, counts).tolist() == [True, False, False, False]


def test_classifier_agreement_identity_and_destroyed(classifier):
    backbone, tail = Backbone(classifier, 10), Tail(classifier, 10)
    with torch.no_grad():
        residual = backbone(generated_images()[:3])
    same = classifier_agreement(tail, residual, residual[:, 5:])
    assert same["top1_agreement"] == 1.0 and same["mean_kl"] < 1e-6
    destroyed = classifier_agreement(tail, residual, torch.zeros_like(residual[:, 5:]))
    assert destroyed["mean_kl"] > 0.01
