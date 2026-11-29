"""`livescope` command line entry point. All I/O-facing wiring lives here."""
import argparse
import sys
from pathlib import Path

W2_ONLY = {
    "demo-candidates": "rank demo feature candidates on owner photos",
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
    """Committed owner photos (ADR-040); parity uses them once they exist, generated images until then."""
    return sorted(p for p in OWNER_PHOTOS.glob("*") if p.suffix.lower() in {".jpg", ".jpeg", ".png"})


def run_export(args: argparse.Namespace) -> int:
    import json
    import shutil

    from livescope_ml.backbone import load_classifier
    from livescope_ml.paths import git_short_commit, shared_artifacts_dir

    modes = sum(bool(m) for m in (args.stub, args.sae, args.parity, args.contract_update))
    if modes != 1:
        print("livescope export: pass exactly one of --stub, --sae RUN_DIR, --parity SET_DIR, --contract-update SET_DIR",
              file=sys.stderr)
        return 2
    if args.contract_update:
        from livescope_ml.export.coreml import update_contract

        print(json.dumps(update_contract(Path(args.contract_update), git_short_commit()), indent=1))
        return 0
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


def add_image_source_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--subset", help="Open Images subset CSV from `livescope stats --make-subset` (uses its split)")
    p.add_argument("--split", default="stats", choices=("stats", "causal"), help="subset split (default stats)")
    p.add_argument("--images", required=True, help="one photo, or a folder (Open Images <id>.jpg, or any jpg/png)")


def example_images(args: argparse.Namespace):
    """(ExampleImage list, attribution dict by id) from an Open Images subset or a plain folder."""
    from livescope_ml.data.openimages import image_path, open_upright, read_subset_csv
    from livescope_ml.stats import ExampleImage, folder_images

    folder = Path(args.images)
    if folder.is_file():
        from functools import partial

        from livescope_ml.stats import open_exif_upright

        return [ExampleImage(folder.stem, partial(open_exif_upright, folder))], {}
    if not args.subset:
        return folder_images(folder), {}
    subset = read_subset_csv(Path(args.subset))
    records = [r for r in getattr(subset, args.split) if image_path(folder, r.image_id).exists()]
    from functools import partial

    images = [ExampleImage(r.image_id, partial(open_upright, image_path(folder, r.image_id), r.rotation))
              for r in records]
    return images, {r.image_id: r.attribution() for r in records}


def add_stats_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--make-subset", metavar="IMAGE_INFO_CSV",
                   help="only write the seeded 5,500-image CC BY 2.0 subset CSV (--out FILE) and exit")
    p.add_argument("--full", action="store_true", help="with --make-subset: every CC BY 2.0 image in the stats split")
    p.add_argument("--download", action="store_true", help="with --subset: fetch missing subset images into --images")
    p.add_argument("--download-split", default="all", choices=("all", "stats", "causal"),
                   help="with --download: which split of the subset to fetch (default all)")
    p.add_argument("--sae", help="SAE run or set directory")
    p.add_argument("--subset", help="Open Images subset CSV (uses --split)")
    p.add_argument("--split", default="stats", choices=("stats", "causal"))
    p.add_argument("--images", help="image folder")
    p.add_argument("--out", help="output directory (or the subset CSV with --make-subset)")
    p.add_argument("--batch-size", type=int, default=64)
    p.add_argument("--device", default="auto", help="cuda, mps, cpu or auto (default)")
    p.add_argument("--workers", type=int, default=16)
    p.add_argument("--seed", type=int, default=0)


def run_stats(args: argparse.Namespace) -> int:
    from livescope_ml.data import openimages

    if (args.make_subset or not args.download) and not args.out:
        print("livescope stats: --out is required", file=sys.stderr)
        return 2
    if args.make_subset:
        records = openimages.read_image_info(Path(args.make_subset))
        subset = (openimages.Subset(stats=records, causal=[]) if args.full
                  else openimages.seeded_subset(records, seed=args.seed))
        openimages.write_subset_csv(subset, Path(args.out))
        print(f"wrote {args.out}: {len(subset.stats)} stats + {len(subset.causal)} causal images")
        return 0
    if args.download:
        subset = openimages.read_subset_csv(Path(args.subset))
        records = {"all": subset.stats + subset.causal, "stats": subset.stats, "causal": subset.causal}[args.download_split]
        failures = openimages.download(records, Path(args.images), workers=args.workers)
        print(f"downloaded subset; {len(failures)} failures")
        for failure in failures[:20]:
            print(f"  {failure}", file=sys.stderr)
        return 0
    if not (args.sae and args.images):
        print("livescope stats: --sae and --images are required", file=sys.stderr)
        return 2
    from livescope_ml.backbone import Backbone, load_classifier
    from livescope_ml.checkpoint import WEIGHTS, load_sae, sae_id
    from livescope_ml.stats import compute_stats, write_stats

    sae = load_sae(Path(args.sae))
    images, _ = example_images(args)
    backbone = Backbone(load_classifier(), sae.config.layer, sae.config.input_size)
    acc = compute_stats(backbone, sae, images, _device(args.device), args.batch_size, args.workers, args.seed)
    paths = write_stats(acc, images, sae.config.groups, Path(args.out), sae_id(Path(args.sae) / WEIGHTS),
                        sae.config.input_size)
    print(f"wrote {paths[0]} and {paths[1]} over {acc.images} images")
    return 0


def add_crops_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--stats", required=True, help="directory with stats.parquet and top_examples.parquet")
    p.add_argument("--out", required=True, help="crops directory (thumbs/ and review/)")
    p.add_argument("--thumbs", type=int, default=4, help="app thumbnails per feature (default 4)")
    p.add_argument("--review-features", type=int, default=50, help="features sampled for the M1 sheet (default 50)")
    p.add_argument("--review-crops", type=int, default=12, help="review crops per sampled feature (default 12)")
    p.add_argument("--workers", type=int, default=1, help="crop rendering processes (default 1)")
    p.add_argument("--seed", type=int, default=0)
    add_image_source_args(p)


def run_crops(args: argparse.Namespace) -> int:
    import json

    import numpy as np
    import pyarrow.parquet as pq

    from livescope_ml.backbone import grid_side
    from livescope_ml.crops import render_example_crops
    from livescope_ml.review import sample_unlabelled

    stats_dir = Path(args.stats)
    stats = pq.read_table(stats_dir / "stats.parquet")
    meta = stats.schema.metadata or {}
    examples = pq.read_table(stats_dir / "top_examples.parquet").to_pydict()
    sample = sample_unlabelled(np.asarray(stats.column("images")), args.seed, args.review_features)
    images, _ = example_images(args)
    loaders = {img.image_id: img.open for img in images}
    size = int(meta.get(b"input_size", b"224"))
    counts = render_example_crops(examples, loaders, grid_side(size), Path(args.out), args.thumbs,
                                  set(sample.features), args.review_crops, args.workers)
    (Path(args.out) / "review_sample.json").write_text(json.dumps(
        {"features": sample.features, "eligible": sample.eligible, "excluded_below_floor": sample.excluded_below_floor,
         "sae_id": meta.get(b"sae_id", b"").decode()}, indent=1) + "\n")
    print(json.dumps(counts))
    return 0


def add_review_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("action", choices=("build",), help="build a review sheet (score is w2)")
    p.add_argument("--unlabelled", action="store_true", help="M1 unlabelled sheet (required in w1)")
    p.add_argument("--crops", required=True, help="crops directory with review_sample.json and review/")
    p.add_argument("--layer", type=int, required=True, help="layer shown in the sheet title")
    p.add_argument("--out", required=True, help="output HTML path (a CSV template is written next to it)")


def run_review(args: argparse.Namespace) -> int:
    import json

    from livescope_ml.review import ReviewSample, build_unlabelled_sheet

    if not args.unlabelled:
        print("livescope review build: only --unlabelled is available until w2", file=sys.stderr)
        return 2
    crops = Path(args.crops)
    meta = json.loads((crops / "review_sample.json").read_text())
    sample = ReviewSample(meta["features"], meta["eligible"], meta["excluded_below_floor"])
    out = build_unlabelled_sheet(sample, crops, Path(args.out), args.layer, meta.get("sae_id", ""))
    print(f"wrote {out} ({len(sample.features)} features; {sample.excluded_below_floor} below the example floor)")
    return 0


def add_bundle_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--check", metavar="CATALOG_DIR", help="validate a FeatureCatalog folder (and owner fixtures)")
    p.add_argument("--interim", action="store_true", help="write the interim catalog (real thumbnails, no labels)")
    p.add_argument("--set", help="SAE set directory (sae.safetensors, metrics.json, models)")
    p.add_argument("--stats", help="directory with stats.parquet and top_examples.parquet")
    p.add_argument("--crops", help="crops directory with thumbs/")
    p.add_argument("--subset", help="Open Images subset CSV for attributions")
    p.add_argument("--metrics", help="metrics JSON (default: <set>/metrics.json)")
    p.add_argument("--labels", help="label directory with labels.json and scores.json: write the labelled catalog")
    p.add_argument("--threshold", type=float, default=0.75, help="confidence threshold for shown labels")
    p.add_argument("--out", help="output FeatureCatalog directory (default: <set>/FeatureCatalog)")


def run_bundle(args: argparse.Namespace) -> int:
    import json

    from livescope_ml import bundle

    if args.check:
        catalog = Path(args.check)
        errors = bundle.validate_bundle(catalog)
        fixtures = bundle.owner_fixtures(OWNER_PHOTOS)
        if not fixtures:
            print(f"named top-1 check skipped: {bundle.NO_OWNER_FIXTURES}")
        elif not (catalog.parent / "LiveScopeEncoder.mlpackage").exists():
            errors.append(f"owner fixtures exist but no models next to {catalog}")
        else:
            errors += bundle.named_top1_failures(catalog.parent, fixtures)
        for error in errors:
            print(f"bundle FAIL: {error}", file=sys.stderr)
        print("bundle check passed" if not errors else f"bundle check failed ({len(errors)} errors)")
        return 1 if errors else 0
    if not ((args.interim or args.labels) and args.set and args.stats and args.crops):
        print("livescope bundle: pass --check DIR, or --interim/--labels with --set, --stats and --crops",
              file=sys.stderr)
        return 2
    from livescope_ml.data.openimages import read_subset_csv

    set_dir = Path(args.set)
    metrics = json.loads(Path(args.metrics or set_dir / "metrics.json").read_text())
    attributions = {}
    if args.subset:
        subset = read_subset_csv(Path(args.subset))
        attributions = {r.image_id: r.attribution() for r in subset.stats + subset.causal}
    out = Path(args.out) if args.out else set_dir / "FeatureCatalog"
    labels = None
    if args.labels:
        from livescope_ml.label.score import label_shown

        label_dir = Path(args.labels)
        raw = json.loads((label_dir / "labels.json").read_text())["labels"]
        scores = json.loads((label_dir / "scores.json").read_text())["scores"] if (label_dir / "scores.json").exists() else {}
        labels = {}
        for f, entry in raw.items():
            conf = scores.get(f, {}).get("confidence")
            labels[int(f)] = {**entry, "confidence": conf,
                              "shown": label_shown(conf, entry.get("consistency"), args.threshold)}
    summary = bundle.build_interim(set_dir, Path(args.stats), Path(args.crops), metrics, attributions, out, labels)
    print(json.dumps(summary, indent=1))
    errors = bundle.validate_bundle(out)
    for error in errors:
        print(f"bundle FAIL: {error}", file=sys.stderr)
    return 1 if errors else 0


def add_analysis_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--sae", required=True, help="SAE run or set directory")
    p.add_argument("--stats", help="stats directory (scale, dense, eligibility); default: <sae>/FeatureCatalog")
    p.add_argument("--limit", type=int, default=None, help="use at most this many images")
    p.add_argument("--batch-size", type=int, default=32)
    p.add_argument("--device", default="auto", help="cuda, mps, cpu or auto (default)")
    p.add_argument("--workers", type=int, default=4)
    add_image_source_args(p)


def _analysis_setup(args: argparse.Namespace):
    from livescope_ml.backbone import Backbone, Tail, load_classifier
    from livescope_ml.checkpoint import load_sae

    sae = load_sae(Path(args.sae))
    classifier = load_classifier()
    device = _device(args.device)
    backbone = Backbone(classifier, sae.config.layer, sae.config.input_size)
    tail = Tail(classifier, sae.config.layer).to(device).eval()
    images, _ = example_images(args)
    return sae, backbone, tail, images[: args.limit] if args.limit else images, feature_table(args), device


def feature_table(args: argparse.Namespace):
    """Stats directory when given (offline evals), else the set's own catalog (what a judge or the app has)."""
    from livescope_ml.frames import FeatureTable

    if args.stats:
        return FeatureTable.from_stats(Path(args.stats))
    import json

    catalog = Path(args.sae) / "FeatureCatalog" / "catalog.json"
    if not catalog.exists():
        raise SystemExit(f"no --stats given and no catalog at {catalog}")
    # Like the app: a labelled catalog ranks only features with a shown label; an interim one ranks all.
    return FeatureTable.from_catalog(catalog, shown_only=not json.loads(catalog.read_text())["interim"])


def add_causal_args(p: argparse.ArgumentParser) -> None:
    add_analysis_args(p)
    p.add_argument("--out", required=True, help="causal.json path")
    p.add_argument("--rule", default="attribution", choices=("attribution", "top-mass"),
                   help="SC9 feature choice: attribution to p_c (ADR-047, default) or the R1 top-mass rule")
    p.add_argument("--demo-features", help="SC9b: JSON list (or CSV with feature_id) of curated demo features")
    p.add_argument("--sc9b-labels", help="SC9b: label directory (labels.json, scores.json) for related vs unrelated")
    p.add_argument("--threshold", type=float, default=0.75, help="SC9b: confidence threshold for shown labels")
    p.add_argument("--judge-vllm-python", help="SC9b: Python of the vLLM environment for the text judgement")
    p.add_argument("--judge-model", help="SC9b: local VLM directory for the text judgement")
    p.set_defaults(split="causal")


def _demo_features(path: Path) -> list[int]:
    import csv
    import json

    if path.suffix == ".json":
        return [int(f) for f in json.loads(path.read_text())]
    with path.open(newline="") as f:
        return [int(row["feature_id"]) for row in csv.DictReader(f) if row.get("feature_id")]


def run_causal(args: argparse.Namespace) -> int:
    import json

    import torch

    from livescope_ml.causal import image_causal_record, summarise
    from livescope_ml.data.synsets import display_names
    from livescope_ml.frames import analyse

    from livescope_ml.causal import TARGET_SHARE_SC9B, demo_feature_records

    sae, backbone, tail, images, table, device = _analysis_setup(args)
    decoder = sae.decoder_raw_space().detach().float().to(device)
    dense = torch.from_numpy(table.dense).to(device)
    classes = display_names()
    demo = _demo_features(Path(args.demo_features)) if args.demo_features else []
    records, demo_records = [], []
    for i, frame in enumerate(analyse(backbone, sae, images, device, args.batch_size, args.workers)):
        residual, z = frame.residual.to(device), frame.z.to(device)
        record = image_causal_record(tail, residual, z, decoder, dense, seed=i, rule=args.rule)
        records.append({"image_id": frame.image_id, **record})
        if demo:
            demo_records += [{"image_id": frame.image_id, **r}
                             for r in demo_feature_records(tail, residual, z, decoder, dense, demo, seed=i)]
    summary = summarise(records, classes)
    summary["sae_id"] = Path(args.sae).name
    if args.rule == "attribution":
        summary["caveat"] = ("f is chosen by its attribution to the predicted class (ADR-047), so SC9 tests whether a "
                             "class-relevant feature matters more than a comparable one, not a randomly chosen feature")
    result = {"summary": summary, "records": records}
    if demo:
        result["sc9b_demo"] = {"features": demo,
                               "summary": summarise(demo_records, classes, TARGET_SHARE_SC9B, require_margin=False),
                               "records": demo_records}
    if args.sc9b_labels:
        result["sc9b_related"] = _sc9b_related(args, sae, backbone, tail, images, table, device, decoder, dense, classes)
    Path(args.out).write_text(json.dumps(result, indent=1) + "\n")
    print(json.dumps({k: summary[k] for k in ("images", "rule", "control_available_rate",
                                               "share_feature_beats_control", "margin", "pass")}, indent=1))
    return 0


def _sc9b_related(args, sae, backbone, tail, images, table, device, decoder, dense, classes) -> dict:
    """Two passes: collect (label, class) pairs per image, judge them once with the VLM, then ablate."""
    import json

    import torch

    from livescope_ml.causal import TARGET_SHARE_SC9B, class_attribution, judge_pairs, related_record, summarise
    from livescope_ml.frames import analyse
    from livescope_ml.label.score import label_shown
    from livescope_ml.label.vlm import SubprocessVLM

    if not (args.judge_vllm_python and args.judge_model):
        raise SystemExit("--sc9b-labels needs --judge-vllm-python and --judge-model")
    label_dir = Path(args.sc9b_labels)
    labels = json.loads((label_dir / "labels.json").read_text())["labels"]
    scores = json.loads((label_dir / "scores.json").read_text())["scores"]
    shown_ids = {int(f) for f, v in labels.items()
                 if v["label"] and label_shown(scores.get(f, {}).get("confidence"), v.get("consistency"), args.threshold)}
    shown = torch.zeros(sae.config.d_sae, dtype=torch.bool, device=device)
    shown[list(shown_ids)] = True
    pairs, per_image = [], []
    for frame in analyse(backbone, sae, images, device, args.batch_size, args.workers):
        z = frame.z.to(device)
        c, _, _ = class_attribution(tail, frame.residual.to(device), z, decoder)
        active = [int(f) for f in torch.nonzero((z.sum(0) > 0) & shown).flatten()]
        per_image.append(c)
        pairs += [(labels[str(f)]["label"], classes[c]) for f in active]
    judge = SubprocessVLM(Path(args.judge_vllm_python), Path(args.judge_model), Path(args.out).with_suffix(".judge"))
    verdicts = judge_pairs(judge, pairs)
    records, skipped = [], 0
    for i, frame in enumerate(analyse(backbone, sae, images, device, args.batch_size, args.workers)):
        c = per_image[i]
        related = lambda f, c=c: verdicts.get((labels[str(f)]["label"], classes[c]), False)  # noqa: E731
        rec = related_record(tail, frame.residual.to(device), frame.z.to(device), decoder, dense, shown, related, seed=i)
        if rec is None:
            skipped += 1
        else:
            records.append({"image_id": frame.image_id, **rec})
    summary = summarise(records, classes, TARGET_SHARE_SC9B, require_margin=False)
    summary.update(skipped_images=skipped, judged_pairs=len(verdicts),
                   related_pairs=sum(verdicts.values()))
    return {"summary": summary, "records": records}


def add_zoom_args(p: argparse.ArgumentParser) -> None:
    add_analysis_args(p)
    p.add_argument("--metrics", help="metrics.json whose EV per level is reported alongside")
    p.add_argument("--out", required=True, help="zoom.json path")
    p.set_defaults(limit=200)


def run_zoom(args: argparse.Namespace) -> int:
    import json

    from livescope_ml.frames import analyse
    from livescope_ml.zoom import image_zoom_metrics, summarise

    sae, backbone, _, images, table, device = _analysis_setup(args)
    per_image = []
    for frame in analyse(backbone, sae, images, device, args.batch_size, args.workers):
        m = image_zoom_metrics(frame.z.numpy(), frame.slot_ids, frame.slot_values, table.scale, table.groups_of,
                               table.eligible)
        per_image.append({"image_id": frame.image_id, **m})
    ev = json.loads(Path(args.metrics).read_text())["ev"] if args.metrics else None
    summary = summarise(per_image, ev)
    Path(args.out).write_text(json.dumps({"summary": summary, "images": per_image}, indent=1) + "\n")
    print(json.dumps(summary, indent=1))
    return 0


def add_demo_image_args(p: argparse.ArgumentParser) -> None:
    add_analysis_args(p)
    p.add_argument("--level", default="all", choices=("coarse", "mid", "fine", "all"))
    p.add_argument("--out", required=True, help="output folder for <image>-<level>.png")


def run_demo_image(args: argparse.Namespace) -> int:
    import torch

    from livescope_ml.data.synsets import display_names
    from livescope_ml.demo_image import render
    from livescope_ml.frames import analyse
    from livescope_ml.zoom import Level

    sae, backbone, tail, images, table, device = _analysis_setup(args)
    levels = list(Level) if args.level == "all" else [Level[args.level.upper()]]
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    decoder = sae.decoder_raw_space().detach().float()
    tail = tail.cpu()
    dense = torch.from_numpy(table.dense)
    classes = display_names()
    for frame in analyse(backbone, sae, images, device, args.batch_size, 0):
        for level in levels:
            path = out / f"{frame.image_id}-{level.name.lower()}.png"
            render(frame, table, level, tail, decoder, classes, dense).save(path)
            print(path)
    return 0


def add_label_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--sae", required=True, help="SAE run or set directory")
    p.add_argument("--stats", required=True, help="full-validation stats directory")
    p.add_argument("--subset", required=True, help="full Open Images subset CSV (stats split)")
    p.add_argument("--images", required=True, help="Open Images image folder")
    p.add_argument("--out", required=True, help="label directory (crops, grids, labels.json, scores.json)")
    p.add_argument("--vllm-python", required=True, help="Python of the vLLM environment")
    p.add_argument("--model", required=True, help="local VLM directory (Qwen3-VL-8B-Instruct)")
    p.add_argument("--limit-features", type=int, default=None, help="only the first N eligible features (probe)")
    p.add_argument("--relabel-markers", action="store_true",
                   help="label: re-ask features labelled as the red marker; score: rescore only those")
    p.add_argument("--device", default="auto", help="cuda, mps, cpu or auto (default)")
    p.add_argument("--workers", type=int, default=16)
    p.add_argument("--seed", type=int, default=0)


def _label_context(args: argparse.Namespace):
    from livescope_ml.data.openimages import image_path, read_subset_csv
    from livescope_ml.label.pipeline import ImageSource, eligible_features

    features, groups_of = eligible_features(Path(args.stats))
    if args.limit_features:
        features = features[: args.limit_features]
    subset = read_subset_csv(Path(args.subset))
    folder = Path(args.images)
    sources = {r.image_id: ImageSource(image_path(folder, r.image_id), r.rotation) for r in subset.stats
               if image_path(folder, r.image_id).exists()}
    return features, groups_of, sources


def run_label(args: argparse.Namespace) -> int:
    import json
    import pickle

    import pyarrow.parquet as pq

    from livescope_ml.backbone import Backbone, grid_side, load_classifier
    from livescope_ml.checkpoint import load_sae
    from livescope_ml.label import pipeline
    from livescope_ml.label.vlm import SubprocessVLM
    from livescope_ml.stats import ExampleImage

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    if args.relabel_markers:
        from livescope_ml.label.pipeline import eligible_features

        _, groups_of = eligible_features(Path(args.stats))
        vlm = SubprocessVLM(Path(args.vllm_python), Path(args.model), out / "vlm-relabel")
        result = pipeline.relabel_marker_features(vlm, groups_of, out)
        (out / "relabelled.json").write_text(json.dumps(result["features"]) + "\n")
        print(json.dumps(result["summary"]), flush=True)
        return 0
    sae = load_sae(Path(args.sae))
    features, groups_of, sources = _label_context(args)
    examples = pq.read_table(Path(args.stats) / "top_examples.parquet").to_pydict()
    grid = grid_side(sae.config.input_size)
    rendered = pipeline.render_crops(examples, set(features), sources, grid, out, args.workers)
    print(json.dumps({"eligible": len(features), "crops_rendered": rendered}), flush=True)

    outline_pairs: dict[str, list[int]] = {}
    for f, rank, image_id in zip(examples["feature"], examples["rank"], examples["image_id"]):
        if f in set(features) and rank < pipeline.FULL_IMAGES and int(groups_of[f]) in pipeline.FULL_IMAGE_GROUPS:
            outline_pairs.setdefault(image_id, []).append(int(f))
    pool = set(pipeline.pool_image_ids(sorted(sources), args.seed))
    ids = sorted(pool | set(outline_pairs))
    from functools import partial

    images = [ExampleImage(i, partial(pipeline.open_upright, sources[i].path, sources[i].rotation)) for i in ids]
    backbone = Backbone(load_classifier(), sae.config.layer, sae.config.input_size)
    active_sets, masks = pipeline.gpu_pass(backbone, sae, images, outline_pairs, pool, _device(args.device),
                                           workers=args.workers)
    with (out / "pool.pkl").open("wb") as f:
        pickle.dump(active_sets, f)
    requests = pipeline.write_label_inputs(features, groups_of, examples, sources, masks, sae.config.input_size, out)
    vlm = SubprocessVLM(Path(args.vllm_python), Path(args.model), out / "vlm-labels")
    print(json.dumps(pipeline.run_labels(vlm, requests, out)), flush=True)
    return 0


def run_score(args: argparse.Namespace) -> int:
    import json
    import pickle

    from livescope_ml.backbone import grid_side
    from livescope_ml.checkpoint import load_sae
    from livescope_ml.label import pipeline
    from livescope_ml.label.vlm import SubprocessVLM

    out = Path(args.out)
    sae = load_sae(Path(args.sae))
    features, groups_of, sources = _label_context(args)
    labels = {int(k): v for k, v in json.loads((out / "labels.json").read_text())["labels"].items()}
    features = [f for f in features if f in labels]
    with (out / "pool.pkl").open("rb") as f:
        active_sets = pickle.load(f)
    only = set(json.loads((out / "relabelled.json").read_text())) if args.relabel_markers else None
    vlm = SubprocessVLM(Path(args.vllm_python), Path(args.model), out / ("vlm-rescores" if only else "vlm-scores"))
    summary = pipeline.run_scores(vlm, features, groups_of, labels, active_sets, sources,
                                  grid_side(sae.config.input_size), out, args.seed, only=only)
    print(json.dumps(summary), flush=True)
    return 0


def add_readout_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--set", required=True, help="exported set (models, sae.safetensors)")
    p.add_argument("--stats", required=True, help="stats directory (scale, dense, eligibility)")
    p.add_argument("--images", required=True, help="folder of .jpg/.jpeg/.png images")
    p.add_argument("--level", default="all", choices=("coarse", "mid", "fine", "all"))
    p.add_argument("--out", required=True, help="readout JSON (both backends and their differences)")


def run_readout(args: argparse.Namespace) -> int:
    import hashlib
    import json

    import coremltools as ct
    import numpy as np
    import torch

    from livescope_ml.backbone import Backbone, Tail, load_classifier
    from livescope_ml.checkpoint import load_sae
    from livescope_ml.data.synsets import display_names
    from livescope_ml.export.coreml import COMPUTE_UNITS, ENCODER_NAME, TAIL_NAME, TOPK_NAME, TopKGraph
    from livescope_ml.frames import FeatureTable
    from livescope_ml.preprocess import app_view, to_tensor01
    from livescope_ml.readout import (compare, coreml_activations, pytorch_activations, readout, summarise_rows)
    from livescope_ml.stats import IMAGE_SUFFIXES, open_exif_upright
    from livescope_ml.zoom import Level

    set_dir = Path(args.set)
    sae = load_sae(set_dir)
    cfg = sae.config
    classifier = load_classifier()
    backbone = Backbone(classifier, cfg.layer, cfg.input_size).eval()
    tail = Tail(classifier, cfg.layer).eval()
    topk = TopKGraph(cfg.group_ranges, cfg.slots)
    models = {n: ct.models.MLModel(str(set_dir / f"{n}.mlpackage"), compute_units=COMPUTE_UNITS[n])
              for n in (ENCODER_NAME, TOPK_NAME, TAIL_NAME)}
    table = FeatureTable.from_stats(Path(args.stats))
    decoder = sae.decoder_raw_space().detach().float()
    classes = display_names()
    levels = list(Level) if args.level == "all" else [Level[args.level.upper()]]

    def torch_tail(residual):
        with torch.no_grad():
            return tail(residual).float().numpy()

    def coreml_tail(residual):
        return models[TAIL_NAME].predict({"residual": residual.numpy().astype(np.float16)})["logits"].astype(np.float32)

    results, worst = [], {"original": 0.0, "ablated": 0.0, "control": 0.0, "deltas": 0.0}
    for path in sorted(p for p in Path(args.images).iterdir() if p.suffix.lower() in IMAGE_SUFFIXES):
        view = app_view(open_exif_upright(path), cfg.input_size)
        pt = pytorch_activations(backbone, sae, topk, to_tensor01(view))
        cm = coreml_activations(models[ENCODER_NAME], models[TOPK_NAME], view, cfg.groups)
        entry = {"image": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest(), "levels": []}
        for level in levels:
            a, b = readout(pt, table, level, decoder, torch_tail), readout(cm, table, level, decoder, coreml_tail)
            diff = compare(a, b)
            for key, name in (("original", "max_abs_diff_original"), ("ablated", "max_abs_diff_ablated"),
                              ("control", "max_abs_diff_control"), ("deltas", "max_abs_diff_deltas")):
                worst[key] = max(worst[key], diff.get(name, 0.0))
            entry["levels"].append({"level": level.name.lower(), "pytorch_fp32_cpu": summarise_rows(a, classes),
                                    "coreml_fp16": summarise_rows(b, classes), "difference": diff})
        results.append(entry)
    doc = {
        "set": set_dir.name, "sae_id": set_dir.name,
        "preprocessing": "EXIF-upright, centre square crop, PIL Lanczos resize to %d, 8-bit RGB; ImageNet mean/std "
                         "inside the model" % cfg.input_size,
        "pytorch": "PyTorch fp32 on CPU (what `livescope demo-image` renders)",
        "coreml": "LiveScopeEncoder CPU_AND_NE -> LiveScopeTopK CPU_ONLY -> LiveScopeTail CPU_AND_NE, fp16",
        "ablation": "feature = strongest rail feature at the level; control matched on mass and active patches "
                    "(random-direction fallback); edits built in fp32 from W_dec / c",
        "max_abs_diff": {k: round(v, 5) for k, v in worst.items()},
        "images": results,
    }
    Path(args.out).write_text(json.dumps(doc, indent=1) + "\n")
    print(json.dumps(doc["max_abs_diff"]))
    return 0


def add_results_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--set", action="append", required=True, metavar="LAYER=DIR",
                   help="release set per layer, e.g. 11=$ARTIFACTS/4addb00fe6ff (repeat for each layer)")
    p.add_argument("--project", default="results/project-numbers.json",
                   help="hand-kept project numbers with their sources (rental cost, app size, device checks)")
    p.add_argument("--out", default="results", help="output folder (numbers.json, results.md, figures/)")


def run_results(args: argparse.Namespace) -> int:
    import json

    from livescope_ml.results import figures, layer_numbers, results_markdown

    sets = {}
    for item in args.set:
        layer, _, path = item.partition("=")
        sets[int(layer)] = Path(path)
    out = Path(args.out)
    (out / "figures").mkdir(parents=True, exist_ok=True)
    numbers = {
        "layers": {d.name: layer_numbers(d, f"artifacts/{d.name}") for d in sets.values()},
        "project": json.loads(Path(args.project).read_text()),
        "figures": [str(p.relative_to(out)) for p in figures(sets, out / "figures")],
    }
    (out / "numbers.json").write_text(json.dumps(numbers, indent=1) + "\n")
    (out / "results.md").write_text(results_markdown(numbers))
    print(f"wrote {out / 'numbers.json'}, {out / 'results.md'} and {len(numbers['figures'])} figures")
    return 0


def add_gallery_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--set", required=True, help="release set (sae.safetensors, config.json, FeatureCatalog/)")
    p.add_argument("--photo", action="append", required=True, metavar="NAME=PATH",
                   help="gallery photo with a short name, e.g. dog=.cache/oi-causal/716c8c4a707a478a.jpg (repeat)")
    p.add_argument("--ablate", action="append", default=[], metavar="NAME=FEATURE",
                   help="extra Fine render ablating a chosen feature (catalog label or id), e.g. 'dog=dog nose'")
    p.add_argument("--subset", required=True, help="Open Images subset CSV with the photos' attribution rows")
    p.add_argument("--out", default="../docs/gallery", help="gallery folder (default ../docs/gallery)")


def run_gallery(args: argparse.Namespace) -> int:
    import csv
    from functools import partial

    import torch

    from livescope_ml.ablation import causal_batch
    from livescope_ml.backbone import Backbone, Tail, load_classifier
    from livescope_ml.checkpoint import load_sae
    from livescope_ml.data.openimages import CC_BY_2
    from livescope_ml.data.synsets import display_names
    from livescope_ml.demo_image import render
    from livescope_ml.frames import FeatureTable, analyse
    from livescope_ml.gallery import GALLERY_JPEG_QUALITY, attribution_markdown, index_markdown
    from livescope_ml.stats import ExampleImage, open_exif_upright
    from livescope_ml.zoom import Level

    set_dir, out = Path(args.set), Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    sae = load_sae(set_dir)
    classifier = load_classifier()
    backbone = Backbone(classifier, sae.config.layer, sae.config.input_size)
    tail = Tail(classifier, sae.config.layer).eval()
    table = FeatureTable.from_catalog(set_dir / "FeatureCatalog" / "catalog.json", shown_only=True)
    decoder = sae.decoder_raw_space().detach().float()
    dense = torch.from_numpy(table.dense)
    classes = display_names()
    photos = dict(item.split("=", 1) for item in args.photo)
    ablations = dict(item.split("=", 1) for item in args.ablate)
    rows_by_id = {r["ImageID"]: r for r in csv.DictReader(open(args.subset, newline="", encoding="utf-8"))}

    def resolve(feature: str, frame) -> int:
        """A label may name several features: prefer the one on the Fine rail (what the app shows), then mass."""
        from livescope_ml.zoom import build_rail, slot_scores

        if feature.lstrip("#").isdigit():
            return int(feature.lstrip("#"))
        mass = frame.z.sum(0)
        matches = [i for i, label in enumerate(table.labels) if label == feature and mass[i] > 0]
        if not matches:
            raise SystemExit(f"no active feature labelled {feature!r} in this photo")
        scores = slot_scores(frame.slot_ids, frame.slot_values, table.scale, frame.z.shape[1])
        on_rail = set(build_rail(scores, table.groups_of, table.eligible, Level.FINE).features)
        return max(matches, key=lambda i: (i in on_rail, float(mass[i])))

    def readout_line(frame, feature: int) -> str:
        """Top-2 original classes, and their probabilities without the feature and without the control."""
        batch = causal_batch(frame.residual, frame.z, decoder, dense, seed=0, feature=feature)
        with torch.no_grad():
            probs = torch.softmax(tail(batch.residual).float(), -1)
        top = [int(c) for c in probs[0].topk(2).indices]
        control = table.name(batch.control) if batch.control is not None else "a random direction"

        def row(r: int) -> str:
            return ", ".join(f"{classes[c]} {probs[r, c]:.2f}" for c in top)

        return f"original {row(0)}; without {table.name(feature)}: {row(1)}; without {control}: {row(2)}"

    index_rows, credits = [], []
    for name, path in photos.items():
        path = Path(path)
        image = ExampleImage(name, partial(open_exif_upright, path))
        frame = next(analyse(backbone, sae, [image], torch.device("cpu"), 1, 0))
        files = []
        for level in Level:
            file = f"{name}-{level.name.lower()}.jpg"
            render(frame, table, level, tail, decoder, classes, dense).convert("RGB").save(
                out / file, "JPEG", quality=GALLERY_JPEG_QUALITY)
            files.append((level.name.capitalize(), file))
        summary = []
        if name in ablations:
            feature = resolve(ablations[name], frame)
            slug = table.labels[feature].replace(" ", "-").replace("'", "") or f"feature-{feature}"
            file = f"{name}-fine-ablate-{slug}.jpg"
            render(frame, table, Level.FINE, tail, decoder, classes, dense, ablate=feature).convert("RGB").save(
                out / file, "JPEG", quality=GALLERY_JPEG_QUALITY)
            files.append((f"Fine, ablating {table.name(feature)}", file))
            summary.append(f"Chosen ablation: {readout_line(frame, feature)}.")
        index_rows.append({"name": name, "files": files, "summary": " ".join(summary) or
                           "Auto-picked ablation: the strongest rail feature at each level."})
        row = rows_by_id[path.stem]
        credits.append((name, {"imageId": path.stem, "author": row["Author"], "authorUrl": row["AuthorProfileURL"],
                               "originalUrl": row["OriginalURL"], "license": row["License"] or CC_BY_2}))
    (out / "index.md").write_text(index_markdown(index_rows, set_dir.name, sae.config.layer))
    (out / "ATTRIBUTION.md").write_text(attribution_markdown(credits))
    total = sum(p.stat().st_size for p in out.iterdir())
    print(f"wrote {len(list(out.glob('*.jpg')))} images, index.md and ATTRIBUTION.md to {out} ({total / 1e6:.2f} MB)")
    return 0


def add_export_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--stub", action="store_true", help="export the contract stub set from a seeded random SAE")
    p.add_argument("--sae", help="export a trained SAE run directory (default out: $ARTIFACTS/<sae-id>)")
    p.add_argument("--parity", help="run parity + Mac latency on an exported set directory (writes parity.json)")
    p.add_argument("--contract-update", help="move an exported set to the current contract (re-export top-k only)")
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
    p.add_argument("--coco", help="COCO root; writes the held-out train2017 images' tokens")
    p.add_argument("--images", help="instead of --coco: a folder of <id>.jpg (e.g. the Open Images subset)")
    p.add_argument("--subset", help="with --images: Open Images subset CSV (its stats split is used)")
    p.add_argument("--limit", type=int, default=2000, help="with --images: at most this many images (default 2000)")
    p.add_argument("--out", required=True, help="output .npy for the eval tokens (fp16, all patches, app view)")
    add_common_model_args(p)


def run_extract(args: argparse.Namespace) -> int:
    from livescope_ml.backbone import Backbone, load_classifier
    from livescope_ml.data.coco import list_coco
    from livescope_ml.data.openimages import image_path, read_subset_csv
    from livescope_ml.extract import write_eval_set

    if bool(args.coco) == bool(args.images):
        print("livescope extract: pass exactly one of --coco or --images", file=sys.stderr)
        return 2
    if args.coco:
        paths = list_coco(Path(args.coco), seed=args.seed, held_out_count=args.held_out_count).held_out
    elif args.subset:
        records = read_subset_csv(Path(args.subset)).stats
        paths = [p for p in (image_path(Path(args.images), r.image_id) for r in records) if p.exists()][: args.limit]
    else:
        paths = sorted(Path(args.images).glob("*.jpg"))[: args.limit]
    backbone = Backbone(load_classifier(), args.layer, args.input_size)
    out = write_eval_set(backbone, paths, Path(args.out), _device(args.device), workers=args.workers)
    print(f"wrote {out} ({len(paths)} images)")
    return 0


def add_train_args(p: argparse.ArgumentParser) -> None:
    p.add_argument("--coco", required=True, help="COCO root holding train2017/ and unlabeled2017/")
    p.add_argument("--out", required=True, help="run directory (metrics.jsonl, checkpoints, sae.safetensors)")
    p.add_argument("--tokens", type=int, default=200_000_000, help="training tokens (default 200M)")
    p.add_argument("--batch-size", type=int, default=4096)
    p.add_argument("--buffer-tokens", type=int, default=4_001_792,
                   help="shuffle buffer size in tokens (a multiple of --batch-size; default ~4M)")
    p.add_argument("--norm-tokens", type=int, default=1_000_000, help="tokens used to fit the normalisation")
    p.add_argument("--max-seconds", type=float, default=None, help="stop early after this many seconds")
    p.add_argument("--layers", type=int, nargs="+",
                   help="train one SAE per layer from one shared backbone pass; writes <out>/L<layer>/")
    add_common_model_args(p)


def run_train(args: argparse.Namespace) -> int:
    import json

    from livescope_ml.backbone import Backbone, load_classifier
    from livescope_ml.checkpoint import fit_normalisation
    from livescope_ml.config import SAEConfig, TrainConfig
    from livescope_ml.data.coco import list_coco
    from livescope_ml.sae import MatryoshkaBatchTopKSAE
    from livescope_ml.stream import StreamConfig, activation_stream, collect_tokens
    from livescope_ml.train import train_many

    device = _device(args.device)
    layers = tuple(args.layers) if args.layers else (args.layer,)
    configs = [TrainConfig(sae=SAEConfig(layer=layer, input_size=args.input_size), tokens=args.tokens,
                           batch_size=args.batch_size, seed=args.seed) for layer in layers]
    stream_config = StreamConfig(buffer_tokens=args.buffer_tokens, batch_tokens=args.batch_size,
                                 workers=args.workers, seed=args.seed, layers=layers if args.layers else ())
    listing = list_coco(Path(args.coco), seed=args.seed, held_out_count=args.held_out_count)
    backbone = Backbone(load_classifier(), max(layers), args.input_size)
    buffer = activation_stream(backbone, listing.train, stream_config, device)
    norm_tokens = collect_tokens(buffer, args.norm_tokens).cpu()
    saes = []
    for i, config in enumerate(configs):
        sae = MatryoshkaBatchTopKSAE(config.sae, seed=args.seed + i)
        d = config.sae.d_in
        fit_normalisation(sae, norm_tokens[:, i * d:(i + 1) * d])
        saes.append(sae)
    out = Path(args.out)
    run_dirs = [out / f"L{layer}" for layer in layers] if args.layers else [out]
    batches = (tokens for tokens, _ in buffer)
    summaries = train_many(saes, batches, configs[0], run_dirs, device, max_seconds=args.max_seconds)
    print(json.dumps(dict(zip(map(str, run_dirs), summaries)), indent=1))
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
        ("label", "VLM labels for eligible features (crops, grids, vLLM, one retry)"),
        ("score", "held-out detection scoring of labels (confidence)"),
        ("readout", "causal readouts through PyTorch fp32 and the exported Core ML models, with differences"),
        ("results", "numbers.json, results.md and figures from the release sets"),
        ("gallery", "render docs/gallery (overlays, causal tables, credits) from a release set"),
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
    "stats": (add_stats_args, run_stats),
    "crops": (add_crops_args, run_crops),
    "review": (add_review_args, run_review),
    "bundle": (add_bundle_args, run_bundle),
    "causal": (add_causal_args, run_causal),
    "zoom-check": (add_zoom_args, run_zoom),
    "demo-image": (add_demo_image_args, run_demo_image),
    "readout": (add_readout_args, run_readout),
    "results": (add_results_args, run_results),
    "gallery": (add_gallery_args, run_gallery),
    "label": (add_label_args, run_label),
    "score": (add_label_args, run_score),
}


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
