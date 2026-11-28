import json

import torch

from livescope_ml.checkpoint import fit_normalisation, load_sae
from livescope_ml.config import SAEConfig, TrainConfig
from livescope_ml.sae import MatryoshkaBatchTopKSAE
from livescope_ml.train import lr_at, train

CPU = torch.device("cpu")


def sparse_batches(batch: int, seed: int = 0, n_true: int = 1024, active: int = 6):
    """Tokens that are sparse non-negative combinations of `n_true` unit directions (an SAE can fit them)."""
    gen = torch.Generator().manual_seed(seed)
    dictionary = torch.randn(n_true, 384, generator=gen)
    dictionary /= dictionary.norm(dim=1, keepdim=True)
    while True:
        idx = torch.randint(0, n_true, (batch, active), generator=gen)
        coef = 0.5 + torch.rand(batch, active, generator=gen) * 2
        yield (coef.unsqueeze(-1) * dictionary[idx]).sum(1) + 3.0


def explained_variance(sae, x):
    x_n = sae.normalize(x)
    recon = sae.decode(sae.encode(x_n))
    return float(1 - (x_n - recon).pow(2).sum() / (x_n - x_n.mean(0)).pow(2).sum())


def test_lr_schedule_shape():
    config = TrainConfig(tokens=4096 * 100, batch_size=4096, warmup_steps=10, decay_fraction=0.2, lr=1.0)
    assert lr_at(0, config) == 0.1 and lr_at(9, config) == 1.0 and lr_at(50, config) == 1.0
    assert lr_at(90, config) == 0.5 and abs(lr_at(99, config) - 0.05) < 1e-12


def test_cpu_smoke_reaches_ev_and_checkpoint_reloads(tmp_path):
    torch.manual_seed(0)
    batch = 1024
    config = TrainConfig(sae=SAEConfig(), tokens=batch * 400, batch_size=batch, lr=1e-3, warmup_steps=20,
                         log_every=50, checkpoint_every=100, theta_window_steps=50, dead_window_tokens=50_000)
    sae = MatryoshkaBatchTopKSAE(config.sae)
    stream = sparse_batches(batch)
    fit_normalisation(sae, torch.cat([next(stream) for _ in range(8)]))
    summary = train(sae, stream, config, tmp_path, CPU, max_seconds=55)

    held_out = next(sparse_batches(4096, seed=0))
    ev = explained_variance(sae, held_out)
    assert ev >= 0.9, (ev, summary)

    records = [json.loads(line) for line in (tmp_path / "metrics.jsonl").read_text().splitlines()]
    assert {"nmse", "l0", "l0_group", "dead", "dead_group", "theta", "tokens_per_s"} <= set(records[-1])
    assert len(list(tmp_path.glob("ckpt-*"))) <= 3

    reloaded = load_sae(tmp_path)
    with torch.no_grad():
        x_n = sae.normalize(held_out)
        assert torch.equal(sae.encode(x_n), reloaded.encode(reloaded.normalize(held_out)))
