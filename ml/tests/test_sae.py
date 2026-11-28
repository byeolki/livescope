import torch

from livescope_ml.config import SAEConfig
from livescope_ml.sae import MatryoshkaBatchTopKSAE, ThresholdEstimator

CONFIG = SAEConfig()


def synthetic_tokens(n: int, seed: int) -> torch.Tensor:
    gen = torch.Generator().manual_seed(seed)
    dictionary = torch.randn(4096, CONFIG.d_in, generator=gen)
    dictionary /= dictionary.norm(dim=1, keepdim=True)
    idx = torch.randint(0, 4096, (n, 12), generator=gen)
    coef = torch.rand(n, 12, generator=gen) * 3
    return (coef.unsqueeze(-1) * dictionary[idx]).sum(1) + 0.05 * torch.randn(n, CONFIG.d_in, generator=gen)


def test_batch_topk_keeps_exactly_b_times_k():
    sae = MatryoshkaBatchTopKSAE(CONFIG)
    x = synthetic_tokens(256, seed=1)
    _, z = sae.encode_train(x)
    assert int((z > 0).sum()) == 256 * CONFIG.k


def test_decoder_rows_unit_norm_after_step():
    sae = MatryoshkaBatchTopKSAE(CONFIG)
    opt = torch.optim.Adam(sae.parameters(), lr=1e-2)
    x = synthetic_tokens(128, seed=2)
    _, z = sae.encode_train(x)
    loss = sum((r - x).pow(2).mean() for r in sae.decode_prefixes(z))
    loss.backward()
    sae.project_decoder_grad()
    opt.step()
    sae.normalize_decoder()
    norms = sae.W_dec.detach().norm(dim=1)
    assert torch.allclose(norms, torch.ones_like(norms), atol=1e-5)


def test_prefix_decode_shapes_and_consistency():
    sae = MatryoshkaBatchTopKSAE(CONFIG)
    z = torch.relu(torch.randn(3, 5, CONFIG.d_sae))
    recons = sae.decode_prefixes(z)
    assert [r.shape for r in recons] == [(3, 5, CONFIG.d_in)] * 3
    for m, r in zip(CONFIG.groups, recons):
        assert torch.allclose(r, sae.decode(z, m), atol=1e-3)


def test_inference_threshold_gives_l0_near_k_on_held_out():
    sae = MatryoshkaBatchTopKSAE(CONFIG)
    estimator = ThresholdEstimator(window=50)
    with torch.no_grad():
        for step in range(50):
            _, z = sae.encode_train(synthetic_tokens(512, seed=100 + step))
            estimator.update(z)
        sae.theta.fill_(estimator.value)
        held_out = sae.encode(synthetic_tokens(4096, seed=999))
    l0 = (held_out > 0).sum(-1).float().mean().item()
    assert abs(l0 - CONFIG.k) / CONFIG.k < 0.15, l0


def test_normalize_roundtrip():
    sae = MatryoshkaBatchTopKSAE(CONFIG)
    sae.norm_mu.normal_()
    sae.norm_c.fill_(0.37)
    x = torch.randn(4, CONFIG.d_in)
    assert torch.allclose(sae.denormalize(sae.normalize(x)), x, atol=1e-5)
