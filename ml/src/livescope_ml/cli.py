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


def run_export(args: argparse.Namespace) -> int:
    import json

    from livescope_ml.backbone import load_classifier
    from livescope_ml.paths import git_short_commit, shared_artifacts_dir

    if not args.stub:
        print("livescope export: only --stub is available until a trained SAE exists (pass --stub)", file=sys.stderr)
        return 2
    from livescope_ml.export.stub import export_stub

    default_name = "stub" if args.input_size == 224 else f"stub-{args.input_size}"
    out = Path(args.out) if args.out else shared_artifacts_dir() / default_name
    summary = export_stub(load_classifier(), out, args.input_size, args.layer, git_short_commit())
    print(json.dumps({"out": str(out), **summary}, indent=1))
    return 0


def add_export_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--stub", action="store_true", help="export the contract stub set from a seeded random SAE")
    p.add_argument("--input-size", type=int, default=224, choices=(224, 196), help="input side S (default 224)")
    p.add_argument("--layer", type=int, default=10, help="read layer L (default 10)")
    p.add_argument("--out", help="output directory (default: $ARTIFACTS/stub or $ARTIFACTS/stub-196)")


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
    "export": (add_export_args, run_export),
}


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
