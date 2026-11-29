# livescope-ml

Python package behind LiveScope: DINOv2-S/14-reg patch activations, a Matryoshka BatchTopK SAE, the three Core ML
models of contract v1, feature statistics, crops, review sheets, causal and zoom checks, and the catalog bundle.
Design: `docs/design/03-ml-pipeline.md` and `docs/design/04-model-contract.md`.

Pretrained weights: DINOv2 ViT-S/14 with registers and its 1-layer ImageNet linear head (Apache-2.0,
https://github.com/facebookresearch/dinov2), downloaded through torch hub into `ml/.cache/torch/` on first use.
Class names: `src/livescope_ml/data/imagenet_synsets.tsv`, generated from
https://storage.googleapis.com/download.tensorflow.org/data/imagenet_class_index.json.

## Local use (Mac)

Requires macOS 14+ on Apple silicon (Core ML prediction and compute plans need macOS), Python 3.12 and
[uv](https://docs.astral.sh/uv/). The first run downloads the DINOv2 weights (~90 MB) into `ml/.cache/torch/`.

```bash
cd ml
uv sync
ARTIFACTS="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/artifacts"
uv run livescope export --stub --out "$ARTIFACTS/stub"          # contract stub set (the contract tests need it)
uv run pytest -q                                                  # without the stub, 16 contract/parity tests skip
uv run livescope --help
uv run livescope export --stub --input-size 196                   # ADR-039 fallback, writes $ARTIFACTS/stub-196
uv run livescope bundle --check "$ARTIFACTS/stub/FeatureCatalog"
```

### See the features of a photo (`demo-image`)

`demo-image` renders what the app shows for one photo at Coarse, Mid and Fine: the Map overlay of the 5 rail
features (labelled ones, as in the app), and the causal readout (original, without the strongest rail feature,
without a matched control). It needs a trained set: the three `.mlpackage` models are not used, only
`sae.safetensors`, `config.json` and `FeatureCatalog/` of the release set (layer 11, `4addb00fe6ff`):

```bash
SET="$ARTIFACTS/4addb00fe6ff"       # or wherever the release set was unpacked
uv run livescope demo-image --sae "$SET" --images path/to/photo.jpg --level all --out demo-out
```

It writes `demo-out/<photo>-coarse.png`, `-mid.png` and `-fine.png` and prints their paths. `--images` also takes a
folder. `livescope readout --set "$SET" --stats ... --images ... --out readout.json` gives the same readout as
numbers through PyTorch and through the exported Core ML models.

### Results and gallery

`ml/results/` (numbers for the writeup and video, with their source files, and 3 figures) and `docs/gallery/`
(the app's view of four Open Images photos, with credits) are generated from the release sets:

```bash
uv sync --group figures
uv run livescope results --set 11="$ARTIFACTS/4addb00fe6ff" --set 10="$ARTIFACTS/0740cd2788a8" --out results
uv run livescope gallery --set "$ARTIFACTS/4addb00fe6ff" --subset runs/subset.csv --ablate "dog=dog nose" \
  --photo dog=.cache/oi-causal/716c8c4a707a478a.jpg --photo car=.cache/oi-causal/ea3ac8fd6e785008.jpg \
  --photo forks=.cache/oi-causal/d03b9c37cc6ceda1.jpg --photo snail=.cache/oi-causal/ed9a50a23df2e446.jpg
```

## Runbook: rental R1 (vast.ai RTX 5090)

One budget-capped session (ADR-044, ADR-045): total project spend <= $7.00, so vast.ai credit never drops below
$1.29; the conductor's watchdog destroys the instance if the projection crosses $1.59, after 7 h, after 45 min of
GPU utilisation < 10% (after a 40-min grace) or if the instance is stopped. Never `stop` an instance, only
destroy it, and check `/tmp/livescope-watchdog/status.json` before every expensive step. The session runs R1
(layers 10 and 11 trained together) and, if the projected spend allows, the R2 labelling in the same rental.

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

COCO 2017 (https://cocodataset.org/#download). In R1 images.cocodataset.org gave only ~5-7 MB/s from Korea,
so `train2017.zip` (19,336,861,798 bytes, the same size as the official file) came from the Hugging Face mirror
`pcuenq/coco-2017-mirror` at ~90 MB/s and `unlabeled2017` was dropped (R1 trained on train2017 only):

```bash
apt-get install -y -qq unzip build-essential   # build-essential: vLLM's triton kernels need a C compiler
mkdir -p /workspace/data/coco && cd /workspace/data/coco
HF_HUB_ENABLE_HF_TRANSFER=1 hf download pcuenq/coco-2017-mirror train2017.zip --repo-type dataset --local-dir .
unzip -q train2017.zip && rm train2017.zip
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

Time exact CUDA BatchTopK and backbone throughput, then a 2-minute streaming probe whose `tokens_per_s` in
`metrics.jsonl` shows whether JPEG decoding keeps up (spike B planning range: training >= 0.5M tokens/s
compute-bound, extraction 3k-6k img/s paced by decoding; if `tokens_per_s` is far below ~400k, raise
`--workers` or check `htop` for decode-bound CPUs before starting):

```bash
uv run --no-sync python scripts/probe_cuda.py
uv run --no-sync livescope train --coco /workspace/data/coco --layers 10 11 --out runs/probe --tokens 50000000 --max-seconds 120 --workers 28
tail -n 2 runs/probe/L10/metrics.jsonl
```

### 5. Train both layers together, then evaluate and analyse each (ADR-044)

`train --layers 10 11` runs the backbone once to block 11, keeps the same sampled patches from blocks 10 and 11,
and trains one SAE per layer on the shared stream, so decoding and extraction are paid once. `scripts/r1.sh`
then runs held-out extraction, eval (COCO held-out and 2,000 Open Images images), stats and crops on the
5,000-image subset, SC9 (`causal`, 500 images) and SC12 (`zoom-check`, 200 images) for each layer:

```bash
tmux new -s r1 'bash scripts/r1.sh 2>&1 | tee runs/r1.log'
```

(If SC1 failed on the device and ADR-039 applies, add layer 9 and `--input-size 196` to the `train` line.)

`metrics.json` holds EV per level, L0 total and per group, per-group active counts and slot overflow, dead and
dense fractions and SC13. If any group's `overflow_mass_share` exceeds 0.05, propose new slot counts (that
group's `active_p95`, total <= 48) to the conductor before the interim bundle (contract 2, RISK-18).

### 5b. R2 labelling in the same session (ADR-044)

The VLM runs in its own environment (vLLM 0.34 pulls its own torch), reached through JSONL files by
`livescope label` and `livescope score`:

```bash
uv venv -p 3.12 /workspace/vllm-env && uv pip install -p /workspace/vllm-env/bin/python vllm "huggingface_hub[hf_transfer]"
HF_HUB_ENABLE_HF_TRANSFER=1 /workspace/vllm-env/bin/hf download Qwen/Qwen3-VL-8B-Instruct --local-dir /workspace/models/Qwen3-VL-8B-Instruct
uv run --no-sync livescope stats --make-subset /workspace/data/oi/image-info.csv --full --out /workspace/data/oi/full.csv
uv run --no-sync livescope stats --download --subset /workspace/data/oi/full.csv --images /workspace/data/oi/images --workers 24
tmux new -s r2 'bash scripts/r2.sh 11 10 2>&1 | tee runs/r2.log; bash scripts/r2-relabel.sh 11 10 2>&1 | tee runs/r2-relabel.log'
```

`scripts/r2.sh` runs full-validation stats and crops, `label` (crops, grids, the GPU pass for outlines and the
easy-negative pool, vLLM with one retry) and `score` (2 held-out trials). `scripts/r2-relabel.sh` re-asks the
features whose label describes the red location box (prompt plus a one-sentence marker note) and rescores them.
R1 measured ~20 req/s for labels and scores; one layer takes ~50 min including stats.

### 6. Copy back and destroy (~5-10 min)

Pack only the small outputs (weights, configs, metrics, causal, zoom, stats, crops, logs); datasets and the
held-out `.npy` activations stay on the rental:

```bash
cd /workspace/ml && tar czf r1-results.tgz --exclude='*.npy' --exclude='ckpt-*' -C runs r1 && ls -lh r1-results.tgz
```

```bash
# on the Mac
mkdir -p ml/runs && scp -P $PORT root@$HOST:/workspace/ml/r1-results.tgz ml/runs/ && tar xzf ml/runs/r1-results.tgz -C ml/runs
scp -P $PORT root@$HOST:/workspace/data/oi/subset.csv ml/runs/r1/
vastai destroy instance $INSTANCE_ID -y && vastai show instances
```

The instance is destroyed (never stopped) as soon as the copy is verified; `vastai show instances` must be empty.

### 7. Mac-side steps (after copy-back, ~20 min per layer)

Core ML conversion, prediction and `MLComputePlan` need macOS, so these run on the Mac (headless, under `nice`):

```bash
cd ml
ARTIFACTS="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/artifacts"
for L in 10 11; do
  RUN=runs/r1/L$L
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
