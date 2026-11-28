# livescope-ml

Python package behind LiveScope: DINOv2-S/14-reg patch activations, a Matryoshka BatchTopK SAE, the three Core ML
models of contract v1, feature statistics, crops, review sheets, causal and zoom checks, and the catalog bundle.
Design: `docs/design/03-ml-pipeline.md` and `docs/design/04-model-contract.md`.

Pretrained weights: DINOv2 ViT-S/14 with registers and its 1-layer ImageNet linear head (Apache-2.0,
https://github.com/facebookresearch/dinov2), downloaded through torch hub into `ml/.cache/torch/` on first use.
Class names: `src/livescope_ml/data/imagenet_synsets.tsv`, generated from
https://storage.googleapis.com/download.tensorflow.org/data/imagenet_class_index.json.

## Local use (Mac)

```bash
cd ml
uv sync
uv run pytest -q
uv run livescope --help
ARTIFACTS="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/artifacts"
uv run livescope export --stub --out "$ARTIFACTS/stub"          # contract stub set for the app
uv run livescope export --stub --input-size 196                   # ADR-039 fallback, writes $ARTIFACTS/stub-196
uv run livescope bundle --check "$ARTIFACTS/stub/FeatureCatalog"
```

## Runbook: rental R1 (vast.ai RTX 5090)

R1 is one continuous session (<= 5 h, <= $6). It starts only after the owner approves the rental, after the
12/2 SC1 device result, and after `uv run pytest -q` passes on the Mac. It trains layers 10 and 11 (layers 9, 10
and 11, possibly at `--input-size 196`, if SC1 failed; ADR-039).

### 1. Rent (owner)

The owner rents the instance; nothing here spends money. Offer filter: 1x RTX 5090, >= 16 vCPUs, >= 64 GB RAM,
>= 150 GB NVMe disk, >= 1 Gbps download, a PyTorch CUDA 12.8 image. With the vast.ai CLI
[verify the query syntax against `vastai search offers --help`]:

```bash
vastai search offers 'gpu_name=RTX_5090 num_gpus=1 cpu_cores_effective>=16 cpu_ram>=64 disk_space>=150 inet_down>=1000' -o 'dph'
```

Note the instance's SSH host and port as `HOST` and `PORT` below.

### 2. Setup (on the rental, ~5 min)

Copy the package from the Mac (the repo is not cloned on the rental, so no token leaves the Mac):

```bash
# on the Mac, from the repo root
rsync -az -e "ssh -p $PORT" --exclude .venv --exclude .cache --exclude runs ml/ root@$HOST:/workspace/ml/
```

```bash
# on the rental
cd /workspace/ml
curl -LsSf https://astral.sh/uv/install.sh | sh && source $HOME/.local/bin/env
uv sync
# The RTX 5090 (Blackwell) needs a CUDA 12.8 build of torch 2.7.0 [verify the default PyPI wheel's CUDA version]:
uv pip install --reinstall torch==2.7.0 torchvision==0.22.0 --index-url https://download.pytorch.org/whl/cu128
uv run --no-sync python -c "import torch; print(torch.cuda.get_device_name(0), torch.version.cuda)"
uv run --no-sync pytest -q tests/test_backbone.py tests/test_sae.py tests/test_train.py
```

From here every command uses `uv run --no-sync` so the CUDA wheel stays installed.

### 3. Downloads (on the rental, ~15-30 min, ~45 GB)

COCO 2017 train + unlabeled (https://cocodataset.org/#download; ~18 GB + ~19 GB zips [verify sizes]):

```bash
mkdir -p /workspace/data/coco && cd /workspace/data/coco
wget -q http://images.cocodataset.org/zips/train2017.zip & wget -q http://images.cocodataset.org/zips/unlabeled2017.zip & wait
unzip -q train2017.zip && unzip -q unlabeled2017.zip && rm train2017.zip unlabeled2017.zip
cd /workspace/ml
```

Open Images V7 validation subset (5,500 CC BY 2.0 images, expected 1-2 GB [verify]). The image-info CSV URL
and the public image bucket layout are in `src/livescope_ml/data/openimages.py` [verify both on the first try,
and the licence string and Rotation sign on a few rows]:

```bash
mkdir -p /workspace/data/oi
curl -sSfo /workspace/data/oi/image-info.csv https://storage.googleapis.com/openimages/2018_04/validation/validation-images-with-rotation.csv
uv run --no-sync livescope stats --make-subset /workspace/data/oi/image-info.csv --out /workspace/data/oi/subset.csv
uv run --no-sync livescope stats --download --subset /workspace/data/oi/subset.csv --images /workspace/data/oi/images --workers 32
```

### 4. First minutes: measure before the long runs

Time exact CUDA BatchTopK and streaming throughput with a 2-minute run; read `tokens_per_s` in
`metrics.jsonl` (spike B planning range: training >= 0.5M tokens/s compute-bound, extraction 3k-6k img/s and
paced by JPEG decoding; if `tokens_per_s` is far below ~400k, raise `--workers` or check `htop` for decode-bound
CPUs before starting):

```bash
uv run --no-sync livescope train --coco /workspace/data/coco --layer 10 --out runs/probe --tokens 50000000 --max-seconds 120 --workers 16
tail -n 3 runs/probe/metrics.jsonl
```

### 5. Train, evaluate and analyse each layer (~25-45 min per layer)

```bash
for L in 10 11; do
  uv run --no-sync livescope extract --coco /workspace/data/coco --layer $L --out runs/heldout-L$L.npy
  uv run --no-sync livescope extract --images /workspace/data/oi/images --subset /workspace/data/oi/subset.csv --limit 2000 --layer $L --out runs/oi-L$L.npy
  uv run --no-sync livescope train --coco /workspace/data/coco --layer $L --out runs/L$L --tokens 200000000 --workers 16
  uv run --no-sync livescope eval --run runs/L$L --held-out runs/heldout-L$L.npy --coco /workspace/data/coco
  uv run --no-sync livescope eval --run runs/L$L --held-out runs/oi-L$L.npy --images /workspace/data/oi/images --out runs/L$L/metrics-openimages.json
  uv run --no-sync livescope stats --sae runs/L$L --subset /workspace/data/oi/subset.csv --images /workspace/data/oi/images --out runs/L$L/stats
  uv run --no-sync livescope crops --stats runs/L$L/stats --subset /workspace/data/oi/subset.csv --images /workspace/data/oi/images --out runs/L$L/crops
  uv run --no-sync livescope causal --sae runs/L$L --stats runs/L$L/stats --subset /workspace/data/oi/subset.csv --images /workspace/data/oi/images --out runs/L$L/causal.json
  uv run --no-sync livescope zoom-check --sae runs/L$L --stats runs/L$L/stats --subset /workspace/data/oi/subset.csv --images /workspace/data/oi/images --metrics runs/L$L/metrics.json --out runs/L$L/zoom.json
done
```

`metrics.json` holds EV per level, L0 total and per group, per-group active counts and slot overflow, dead and
dense fractions and SC13. If any group's `overflow_mass_share` exceeds 0.05, propose new slot counts (that
group's `active_p95`, total <= 48) to the conductor before the interim bundle (contract 2, RISK-18).

### 6. Copy back and destroy (~5-10 min)

```bash
# on the rental: pack the small outputs (no datasets, no activations)
cd /workspace/ml && tar czf r1-results.tgz runs/L*/sae.safetensors runs/L*/config.json runs/L*/train_config.json \
  runs/L*/metrics.jsonl runs/L*/metrics*.json runs/L*/tokens_since_fired.pt runs/L*/causal.json runs/L*/zoom.json \
  runs/L*/stats runs/L*/crops
# on the Mac
mkdir -p ml/runs/r1 && scp -P $PORT root@$HOST:/workspace/ml/r1-results.tgz ml/runs/r1/ && tar xzf ml/runs/r1/r1-results.tgz -C ml/runs/r1
```

Then the owner destroys the instance (`vastai destroy instance <id>`) and confirms it no longer bills.

### 7. Mac-side steps (after copy-back, ~20 min per layer)

Core ML conversion, prediction and `MLComputePlan` need macOS, so these run on the Mac (headless, under `nice`):

```bash
cd ml
ARTIFACTS="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/artifacts"
for L in 10 11; do
  RUN=runs/r1/runs/L$L
  nice -n 10 uv run livescope export --sae $RUN --out "$ARTIFACTS/r1-L$L"
  nice -n 10 uv run livescope export --parity "$ARTIFACTS/r1-L$L"
  nice -n 10 uv run livescope demo-image --sae $RUN --stats $RUN/stats --images .cache/owner-photos --limit 5 --level all --out "$ARTIFACTS/r1-L$L/demo-images"
  uv run livescope review build --unlabelled --crops $RUN/crops --layer $L --out "$ARTIFACTS/r1-L$L/review/review-m1-layer$L.html"
  uv run livescope bundle --interim --set "$ARTIFACTS/r1-L$L" --stats $RUN/stats --crops $RUN/crops --subset runs/r1/subset.csv --out "$ARTIFACTS/r1-L$L/FeatureCatalog"
  uv run livescope bundle --check "$ARTIFACTS/r1-L$L/FeatureCatalog"
done
```

`export --parity` writes `parity.json` (patch cosine, top-10 overlap, tail rows, compute plan, Mac latency). Copy
`subset.csv` back with the results for the attributions (`scp -P $PORT root@$HOST:/workspace/data/oi/subset.csv
ml/runs/r1/`). After the layer is chosen at M1, rename the chosen set to `$ARTIFACTS/<sae-id>` for the app.

### Expected disk, time and cost

| Step | Where | Disk | Time | Cost (at ~$0.5-1.1/h) |
|-|-|-|-|-|
| Setup | rental | ~6 GB (venv + CUDA torch) | ~5 min | ~$0.1 |
| COCO + Open Images downloads | rental | ~40 GB zips, ~45 GB unpacked + 1-2 GB | 15-30 min | ~$0.3-0.5 |
| Probe run | rental | negligible | 2-3 min | negligible |
| Held-out extraction (2,000 COCO + 2,000 OI images) | rental | 393 MB per layer per set | ~1-2 min per layer | negligible |
| Training, 200M tokens | rental | < 100 MB per layer | 11-30 min per layer (spike B, 3-5x slack) | ~$0.5 per layer |
| Eval, stats (5,000 images), crops, causal (500), zoom (200) | rental | ~0.3-0.6 GB crops per layer | ~10 min per layer | ~$0.2 per layer |
| Copy back, destroy | rental -> Mac | ~1 GB | 5-10 min | ~$0.1 |
| Total R1 | | <= 150 GB | 1.5-3 h, budget <= 5 h | <= $6 |
| Mac-side export, parity, demo images, sheets, bundles | Mac | ~90 MB per layer set | ~20 min per layer | none |
