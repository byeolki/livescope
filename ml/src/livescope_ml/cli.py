"""`livescope` command line entry point. All I/O-facing wiring lives here."""
import argparse
import sys
from pathlib import Path

W2_ONLY = {
    "label": "VLM labels for eligible features",
    "score": "held-out detection scoring of labels",
    "demo-candidates": "rank demo feature candidates on owner photos",
    "gallery": "render docs/gallery from a release set",
}


def _not_until_w2(name: str):
    def run(_args: argparse.Namespace) -> int:
        print(f"livescope {name}: not implemented until w2", file=sys.stderr)
        return 2

    return run


def _todo(name: str):
    def run(_args: argparse.Namespace) -> int:
        print(f"livescope {name}: not implemented yet", file=sys.stderr)
        return 2

    return run


OWNER_PHOTOS = Path(__file__).resolve().parents[2] / "tests" / "fixtures" / "owner-photos"


def owner_photo_paths() -> list[Path]:
    return sorted(p for p in OWNER_PHOTOS.glob("*") if p.suffix.lower() in {".jpg", ".jpeg", ".png"})


def run_export(args: argparse.Namespace) -> int:
    import json
    import shutil

    from livescope_ml.backbone import load_classifier
    from livescope_ml.paths import git_short_commit, shared_artifacts_dir

    modes = sum(bool(m) for m in (args.stub, args.sae, args.parity))
    if modes != 1:
        print("livescope export: pass exactly one of --stub, --sae RUN_DIR, --parity SET_DIR", file=sys.stderr)
        return 2
    classifier = load_classifier()
    if args.parity:
        from livescope_ml.export.parity import parity_passes, run_parity

        summary = run_parity(Path(args.parity), classifier, owner_photo_paths())
        (Path(args.parity) / "parity.json").write_text(json.dumps(summary, indent=1) + "\n")
        failures = parity_passes(summary)
        print(json.dumps({k: v for k, v in summary.items() if k != "rows"}, indent=1))
        for failure in failures:
            print(f"parity FAIL: {failure}", file=sys.stderr)
        return 1 if failures else 0
    if args.stub:
        from livescope_ml.export.stub import export_stub

        default_name = "stub" if args.input_size == 224 else f"stub-{args.input_size}"
        out = Path(args.out) if args.out else shared_artifacts_dir() / default_name
        summary = export_stub(classifier, out, args.input_size, args.layer, git_short_commit())
        print(json.dumps({"out": str(out), **summary}, indent=1))
        return 0

    from livescope_ml.checkpoint import CONFIG, WEIGHTS, load_sae, sae_id
    from livescope_ml.export.coreml import ExportInfo, export_models

    run = Path(args.sae)
    sae = load_sae(run)
    sid = sae_id(run / WEIGHTS)
    out = Path(args.out) if args.out else shared_artifacts_dir() / sid
    out.mkdir(parents=True, exist_ok=True)
    for name in (WEIGHTS, CONFIG, "metrics.json", "causal.json", "zoom.json"):
        if (run / name).exists() and (run / name).resolve() != (out / name).resolve():
            shutil.copy2(run / name, out / name)
    c = sae.config
    info = ExportInfo(sae_id=sid, layer=c.layer, input_size=c.input_size, groups=c.groups, slots=c.slots,
                      git=git_short_commit())
    paths = export_models(classifier, sae, info, out)
    print(json.dumps({"out": str(out), "saeId": sid, "models": [p.name for p in paths]}, indent=1))
    return 0


def add_export_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--stub", action="store_true", help="export the contract stub set from a seeded random SAE")
    p.add_argument("--sae", help="export a trained SAE run directory (default out: $ARTIFACTS/<sae-id>)")
    p.add_argument("--parity", help="run parity + Mac latency on an exported set directory (writes parity.json)")
    p.add_argument("--input-size", type=int, default=224, choices=(224, 196), help="stub input side S (default 224)")
    p.add_argument("--layer", type=int, default=10, help="stub read layer L (default 10)")
    p.add_argument("--out", help="output directory (default: $ARTIFACTS/stub, stub-196 or <sae-id>)")


def _device(name: str):
    import torch

    if name == "auto":
        name = "cuda" if torch.cuda.is_available() else ("mps" if torch.backends.mps.is_available() else "cpu")
    return torch.device(name)


def add_common_model_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--layer", type=int, default=10, help="read layer L (default 10)")
    p.add_argument("--input-size", type=int, default=224, choices=(224, 196), help="input side S (default 224)")
    p.add_argument("--device", default="auto", help="cuda, mps, cpu or auto (default)")
    p.add_argument("--workers", type=int, default=16, help="image decode worker processes (default 16)")
    p.add_argument("--seed", type=int, default=0)
    p.add_argument("--held-out-count", type=int, default=2000, help="train2017 images held out (default 2000)")


def add_extract_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--coco", required=True, help="COCO root holding train2017/ and unlabeled2017/")
    p.add_argument("--out", required=True, help="output .npy for the held-out eval tokens (fp16)")
    add_common_model_args(p)


def run_extract(args: argparse.Namespace) -> int:
    from livescope_ml.backbone import Backbone, load_classifier
    from livescope_ml.data.coco import list_coco
    from livescope_ml.extract import write_eval_set

    listing = list_coco(Path(args.coco), seed=args.seed, held_out_count=args.held_out_count)
    backbone = Backbone(load_classifier(), args.layer, args.input_size)
    out = write_eval_set(backbone, listing.held_out, Path(args.out), _device(args.device), workers=args.workers)
    print(f"wrote {out} ({len(listing.held_out)} images)")
    return 0


def add_train_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--coco", required=True, help="COCO root holding train2017/ and unlabeled2017/")
    p.add_argument("--out", required=True, help="run directory (metrics.jsonl, checkpoints, sae.safetensors)")
    p.add_argument("--tokens", type=int, default=200_000_000, help="training tokens (default 200M)")
    p.add_argument("--batch-size", type=int, default=4096)
    p.add_argument("--buffer-tokens", type=int, default=4_000_000, help="shuffle buffer size in tokens")
    p.add_argument("--norm-tokens", type=int, default=1_000_000, help="tokens used to fit the normalisation")
    p.add_argument("--max-seconds", type=float, default=None, help="stop early after this many seconds")
    add_common_model_args(p)


def run_train(args: argparse.Namespace) -> int:
    import json

    from livescope_ml.backbone import Backbone, load_classifier
    from livescope_ml.checkpoint import fit_normalisation
    from livescope_ml.config import SAEConfig, TrainConfig
    from livescope_ml.data.coco import list_coco
    from livescope_ml.sae import MatryoshkaBatchTopKSAE
    from livescope_ml.stream import StreamConfig, activation_stream, collect_tokens
    from livescope_ml.train import train

    device = _device(args.device)
    config = TrainConfig(sae=SAEConfig(layer=args.layer, input_size=args.input_size), tokens=args.tokens,
                         batch_size=args.batch_size, seed=args.seed)
    stream_config = StreamConfig(buffer_tokens=args.buffer_tokens, batch_tokens=args.batch_size,
                                 workers=args.workers, seed=args.seed)
    listing = list_coco(Path(args.coco), seed=args.seed, held_out_count=args.held_out_count)
    backbone = Backbone(load_classifier(), args.layer, args.input_size)
    buffer = activation_stream(backbone, listing.train, stream_config, device)
    sae = MatryoshkaBatchTopKSAE(config.sae, seed=args.seed)
    fit_normalisation(sae, collect_tokens(buffer, args.norm_tokens).cpu())
    batches = (tokens for tokens, _ in buffer)
    summary = train(sae, batches, config, Path(args.out), device, max_seconds=args.max_seconds)
    print(json.dumps(summary, indent=1))
    return 0


def add_eval_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--run", required=True, help="run directory with sae.safetensors and tokens_since_fired.pt")
    p.add_argument("--held-out", required=True, help="held-out eval tokens .npy from `livescope extract`")
    p.add_argument("--coco", help="COCO root; its held-out images feed the SC13 classifier agreement")
    p.add_argument("--images", help="alternative folder of .jpg images for SC13 (app view)")
    p.add_argument("--sc13-images", type=int, default=500, help="images used for SC13 (default 500)")
    p.add_argument("--out", help="metrics JSON path (default: <run>/metrics.json)")
    p.add_argument("--device", default="auto", help="cuda, mps, cpu or auto (default)")
    p.add_argument("--seed", type=int, default=0)
    p.add_argument("--held-out-count", type=int, default=2000, help="train2017 images held out (default 2000)")


def run_eval(args: argparse.Namespace) -> int:
    import json

    import numpy as np
    import torch
    from torch.utils.data import DataLoader

    from livescope_ml.backbone import N_PREFIX, Backbone, Tail, load_classifier
    from livescope_ml.checkpoint import load_sae
    from livescope_ml.data.coco import list_coco
    from livescope_ml.data.loader import EvalDataset
    from livescope_ml.evaluate import classifier_agreement, dead_summary, evaluate_tokens, sae_reconstruction_raw

    device = _device(args.device)
    run = Path(args.run)
    sae = load_sae(run)
    tokens = torch.from_numpy(np.load(args.held_out).astype(np.float32))
    summary, fire_counts = evaluate_tokens(sae, tokens, device=device)
    summary.update(dead_summary(sae.config, torch.load(run / "tokens_since_fired.pt"), fire_counts))

    paths = sorted(Path(args.images).glob("*.jpg")) if args.images else (
        list_coco(Path(args.coco), seed=args.seed, held_out_count=args.held_out_count).held_out if args.coco else [])
    if paths:
        classifier = load_classifier()
        backbone = Backbone(classifier, sae.config.layer, sae.config.input_size).to(device).eval()
        tail = Tail(classifier, sae.config.layer).to(device).eval()
        sae = sae.to(device)
        results = []
        for views, _ in DataLoader(EvalDataset(paths[: args.sc13_images], sae.config.input_size), batch_size=32):
            with torch.no_grad():
                residual = backbone(views.to(device))
                recon = sae_reconstruction_raw(sae, residual[:, N_PREFIX:])
            results.append(classifier_agreement(tail, residual, recon))
        n = sum(r["images"] for r in results)
        summary["sc13"] = {"images": n,
                           "top1_agreement": sum(r["top1_agreement"] * r["images"] for r in results) / n,
                           "mean_kl": sum(r["mean_kl"] * r["images"] for r in results) / n}
    out = Path(args.out) if args.out else run / "metrics.json"
    out.write_text(json.dumps(summary, indent=1) + "\n")
    print(json.dumps({k: summary[k] for k in ("ev", "l0", "dead", "dense_fraction")}, indent=1))
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="livescope", description="LiveScope ML pipeline")
    sub = parser.add_subparsers(dest="command", required=True, metavar="command")
    for name, summary in (
        ("extract", "write the held-out eval activations as one fp16 .npy"),
        ("train", "train a Matryoshka BatchTopK SAE on streamed activations"),
        ("eval", "evaluate an SAE (EV, L0, dead, dense, slot overflow, SC13)"),
        ("stats", "feature statistics and top examples on an image set"),
        ("crops", "render thumbnails and review crops from top examples"),
        ("review", "build owner review sheets"),
        ("causal", "offline causal evaluation (SC9)"),
        ("zoom-check", "Matryoshka zoom visibility check (SC12)"),
        ("export", "export Core ML models (or the contract stub set)"),
        ("bundle", "write or check the feature catalog bundle"),
        ("demo-image", "render an overlay image with top features and a causal table"),
    ):
        p = sub.add_parser(name, help=summary, description=summary)
        p.set_defaults(func=_todo(name))
        if name in COMMAND_ARGS:
            add_args, func = COMMAND_ARGS[name]
            add_args(p)
            p.set_defaults(func=func)
    for name, summary in W2_ONLY.items():
        p = sub.add_parser(name, help=f"{summary} (w2)", description=f"{summary}; not implemented until w2")
        p.set_defaults(func=_not_until_w2(name))
    return parser


COMMAND_ARGS = {
    "extract": (add_extract_args, run_extract),
    "train": (add_train_args, run_train),
    "eval": (add_eval_args, run_eval),
    "export": (add_export_args, run_export),
}


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
