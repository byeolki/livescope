"""Writeup and video numbers (w3-ml T5): `numbers.json`, `results.md` and three PNG figures, every number read
from the release-set file it comes from. Numbers that only exist in reports (rental cost, app size) are passed in
with the report they come from; device numbers are marked as needing a manual check."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np

NEEDS_MANUAL_CHECK = "needs manual check (iPhone 16 Pro)"
SHOWN_THRESHOLDS = (0.6875, 0.75, 0.8125)
SHOWN_CONSISTENCY = 3
BLUE, ORANGE = "#2a78d6", "#eb6834"  # dataviz reference categorical slots 1-2, validated on the light surface
SURFACE, INK, INK_2, GRID = "#fcfcfb", "#0b0b0b", "#52514e", "#e6e5e1"


def _read(path: Path) -> dict:
    return json.loads(path.read_text())


def _cite(value, source: str) -> dict:
    return {"value": value, "source": source}


def layer_numbers(set_dir: Path, rel: str) -> dict:
    """Every per-layer number, each with the set-relative file it was read from (`rel` = how sources are cited)."""
    metrics, oi = _read(set_dir / "metrics.json"), _read(set_dir / "metrics-openimages.json")
    parity, zoom = _read(set_dir / "parity.json"), _read(set_dir / "zoom.json")["summary"]
    causal, topmass = _read(set_dir / "causal.json")["summary"], _read(set_dir / "causal-topmass-mac.json")["summary"]
    config, c2 = _read(set_dir / "config.json"), _read(set_dir / "metrics-oi-causal-contract2.json")
    labels = _read(set_dir / "labels" / "labels.json")
    scores = _read(set_dir / "labels" / "scores.json")["scores"]
    catalog = _read(set_dir / "FeatureCatalog" / "catalog.json")

    def sc9(summary: dict) -> dict:
        return {"share_feature_beats_control": summary["share_feature_beats_control"],
                "median_margin": summary["margin"]["median"], "median_drop_feature": summary["drop_feature"]["median"],
                "median_drop_control": summary["drop_control"]["median"],
                "flip_rate_feature": summary["flip_rate_feature"], "flip_rate_control": summary["flip_rate_control"],
                "control_available_rate": summary["control_available_rate"], "images": summary["images"],
                "pass": summary["pass"]}

    def overflow(groups: list[dict]) -> list[dict]:
        return [{"slots": g["slots"], "active_p50": g["active_p50"], "active_p95": g["active_p95"],
                 "overflow_patch_share": g["overflow_patch_share"], "overflow_mass_share": g["overflow_mass_share"]}
                for g in groups]

    confidences = {f: v["confidence"] for f, v in scores.items() if v["confidence"] is not None}
    labelled = {f for f, v in labels["labels"].items() if v["label"]}
    shown_at = {str(t): sum(1 for f, c in confidences.items()
                            if c >= t and (labels["labels"][f].get("consistency") or 0) >= SHOWN_CONSISTENCY)
                for t in SHOWN_THRESHOLDS}
    latency = parity["latency_mac"]
    return {
        "sae_id": set_dir.name, "layer": config["sae"]["layer"],
        "sc3_parity": _cite({"patch_cos_mean": parity["patch_cos_mean"], "patch_cos_min": parity["patch_cos_min"],
                             "top10_overlap_mean": parity["top10_overlap_mean"],
                             "tail_rows_agree": f"{parity['tail_rows_agree']}/{parity['tail_rows']}",
                             "encoder_ane_share": parity["compute_plan"]["LiveScopeEncoder"]["ane_preferred_share"]},
                            f"{rel}/parity.json"),
        "mac_latency_ms": _cite({"encoder_plus_topk_p50": latency["encoder_plus_topk"]["p50_ms"],
                                 "encoder_plus_topk_p95": latency["encoder_plus_topk"]["p95_ms"],
                                 "tail_batch3_p50": latency["tail_batch3"]["p50_ms"],
                                 "tail_batch3_p95": latency["tail_batch3"]["p95_ms"],
                                 "note": latency["note"]}, f"{rel}/parity.json"),
        "sc4": _cite({"ev_coco_heldout": metrics["ev"], "ev_openimages": oi["ev"], "l0": metrics["l0"],
                      "dead": metrics["dead"], "dense": metrics["dense_fraction"],
                      "train_seconds_both_layers": config["train_seconds"], "train_tokens": 200_000_000},
                     f"{rel}/metrics.json, metrics-openimages.json, config.json"),
        "sc9_attribution_rule": _cite(sc9(causal), f"{rel}/causal.json"),
        "sc9_top_mass_rule": _cite(sc9(topmass), f"{rel}/causal-topmass-mac.json"),
        "sc12": _cite({"map_change_median": zoom["map_change_median"],
                       "fine_only_coverage_median": zoom["fine_only_coverage_median"],
                       "top5_jaccard_median": zoom["top5_jaccard_median"], "pass": zoom["pass"]}, f"{rel}/zoom.json"),
        "sc13": _cite({"coco": metrics["sc13"]["top1_agreement"], "openimages": oi["sc13"]["top1_agreement"]},
                      f"{rel}/metrics.json, metrics-openimages.json"),
        "slot_overflow_contract1_coco": _cite(overflow(metrics["groups"]), f"{rel}/metrics.json"),
        "slot_overflow_contract2_openimages": _cite(overflow(c2["groups"]), f"{rel}/metrics-oi-causal-contract2.json"),
        "labelling": _cite({"eligible": len(labels["labels"]), "labelled": len(labelled),
                            "confidence_median": float(np.median(list(confidences.values()))),
                            "shown_at_threshold": shown_at,
                            "shown_in_catalog": sum(f["labelShown"] for f in catalog["features"]),
                            "catalog_threshold": 0.75}, f"{rel}/labels/labels.json, labels/scores.json"),
    }


def figures(sets: dict[int, Path], out: Path) -> list[Path]:
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    plt.rcParams.update({"font.size": 10, "axes.edgecolor": GRID, "axes.labelcolor": INK_2, "xtick.color": INK_2,
                         "ytick.color": INK_2, "text.color": INK, "axes.facecolor": SURFACE,
                         "figure.facecolor": SURFACE, "axes.spines.top": False, "axes.spines.right": False})
    paths = []

    fig, ax = plt.subplots(figsize=(6.4, 3.6), dpi=150)
    levels = ["Coarse (512)", "Mid (2,048)", "Fine (8,192)"]
    width = 0.36
    for i, (layer, colour) in enumerate(zip(sorted(sets), (BLUE, ORANGE))):
        ev = _read(sets[layer] / "metrics.json")["ev"]
        x = np.arange(3) + (i - 0.5) * width
        bars = ax.bar(x, ev, width - 0.03, color=colour, label=f"layer {layer}", zorder=3)
        for bar, v in zip(bars, ev):
            ax.text(bar.get_x() + bar.get_width() / 2, v + 0.01, f"{v:.2f}", ha="center", va="bottom", fontsize=8,
                    color=INK_2)
    ax.axhline(0.75, color=INK_2, lw=1, ls=(0, (4, 3)), zorder=2)
    ax.text(-0.45, 0.76, "SC4 gate 0.75 (Fine)", ha="left", va="bottom", fontsize=8, color=INK_2)
    ax.set_xticks(np.arange(3), levels)
    ax.set_ylim(0, 1)
    ax.set_ylabel("explained variance")
    ax.grid(axis="y", color=GRID, lw=0.8, zorder=0)
    ax.set_title("Explained variance per Matryoshka level (COCO held-out)", loc="left", fontsize=10)
    ax.legend(frameon=False, loc="upper left")
    fig.tight_layout()
    paths.append(out / "ev-per-level.png")
    fig.savefig(paths[-1])
    plt.close(fig)

    records = _read(sets[max(sets)] / "causal.json")["records"]
    drop_f = np.array([r["drop_feature"] for r in records])
    drop_g = np.array([r["drop_control"] for r in records])
    fig, ax = plt.subplots(figsize=(6.4, 3.6), dpi=150)
    bins = np.linspace(-0.3, 1.0, 53)
    ax.hist(drop_g, bins=bins, histtype="step", lw=2, color=ORANGE,
            label=f"matched control (median {np.median(drop_g):.3f})", zorder=3)
    ax.hist(drop_f, bins=bins, histtype="step", lw=2, color=BLUE,
            label=f"ablated feature (median {np.median(drop_f):.3f})", zorder=3)
    for values, colour in ((drop_f, BLUE), (drop_g, ORANGE)):
        ax.axvline(float(np.median(values)), color=colour, lw=1, ls=(0, (4, 3)), zorder=2)
    ax.set_xlabel("drop in the predicted class's probability")
    ax.set_ylabel("images")
    ax.grid(axis="y", color=GRID, lw=0.8, zorder=0)
    ax.set_title(f"SC9, layer {max(sets)}: ablation vs matched control ({len(records)} images, dashed = median)",
                 loc="left", fontsize=10)
    ax.legend(frameon=False)
    fig.tight_layout()
    paths.append(out / "sc9-drop-distribution.png")
    fig.savefig(paths[-1])
    plt.close(fig)

    features = _read(sets[max(sets)] / "FeatureCatalog" / "catalog.json")["features"]
    frequency = np.array([f["frequency"] for f in features])
    alive = frequency[frequency > 0]
    fig, ax = plt.subplots(figsize=(6.4, 3.6), dpi=150)
    ax.hist(np.log10(alive), bins=48, color=BLUE, edgecolor=SURFACE, lw=0.6, zorder=3)
    ax.axvline(np.log10(0.15), color=INK_2, lw=1, ls=(0, (4, 3)), zorder=2)
    ax.text(np.log10(0.15) - 0.05, ax.get_ylim()[1] * 0.92, "dense (> 15%)", ha="right", fontsize=8, color=INK_2)
    ax.set_xlabel("log10 share of patches where the feature fires")
    ax.set_ylabel("features")
    ax.grid(axis="y", color=GRID, lw=0.8, zorder=0)
    ax.set_title(f"Feature frequency, layer {max(sets)} ({len(alive):,} of {len(frequency):,} features fire on "
                 "Open Images validation)", loc="left", fontsize=9)
    fig.tight_layout()
    paths.append(out / "feature-frequency.png")
    fig.savefig(paths[-1])
    plt.close(fig)
    return paths


def _pct(x: float) -> str:
    return f"{100 * x:.1f}%"


def results_markdown(numbers: dict) -> str:
    layers = numbers["layers"]
    order = sorted(layers, key=lambda k: layers[k]["layer"], reverse=True)
    lines = ["# LiveScope results", "",
             f"Generated by `livescope results` from the release sets ({', '.join(order)}). Every number links to the",
             "file it was read from; `numbers.json` holds the same numbers for the video and the writeup. Device numbers",
             "are not measured here.", "",
             "| Metric | " + " | ".join(f"layer {layers[k]['layer']} (`{k}`)" for k in order) + " | Gate | Source |",
             "|-|" + "-|" * len(order) + "-|-|"]

    def row(name, fn, gate, source_key):
        cells = " | ".join(fn(layers[k]) for k in order)
        lines.append(f"| {name} | {cells} | {gate} | `{layers[order[0]][source_key]['source']}` |")

    row("SC4 EV Coarse / Mid / Fine (COCO held-out)", lambda l: " / ".join(f"{v:.3f}" for v in l["sc4"]["value"]["ev_coco_heldout"]), "Fine >= 0.75", "sc4")
    row("EV Coarse / Mid / Fine (Open Images)", lambda l: " / ".join(f"{v:.3f}" for v in l["sc4"]["value"]["ev_openimages"]), "-", "sc4")
    row("L0 (active features per patch)", lambda l: f"{l['sc4']['value']['l0']:.1f}", "~32", "sc4")
    row("Dead features", lambda l: _pct(l["sc4"]["value"]["dead"]), "< 10%", "sc4")
    row("Dense features (> 15% of patches)", lambda l: _pct(l["sc4"]["value"]["dense"]), "-", "sc4")
    row("Training time (both layers, 200M tokens, one RTX 5090)", lambda l: f"{l['sc4']['value']['train_seconds_both_layers'] / 60:.0f} min", "<= 8 h", "sc4")
    row("SC3 patch cosine mean / min", lambda l: f"{l['sc3_parity']['value']['patch_cos_mean']:.4f} / {l['sc3_parity']['value']['patch_cos_min']:.4f}", ">= 0.99", "sc3_parity")
    row("SC3 top-10 overlap; tail top-1", lambda l: f"{l['sc3_parity']['value']['top10_overlap_mean']:.3f}; {l['sc3_parity']['value']['tail_rows_agree']}", ">= 0.80", "sc3_parity")
    row("Encoder ops on the Neural Engine", lambda l: _pct(l["sc3_parity"]["value"]["encoder_ane_share"]), ">= 95%", "sc3_parity")
    row("SC9 (ADR-047): share f beats control; median margin", lambda l: f"{_pct(l['sc9_attribution_rule']['value']['share_feature_beats_control'])}; {l['sc9_attribution_rule']['value']['median_margin']:.3f}", ">= 80%; >= 0.05", "sc9_attribution_rule")
    row("SC9 median drop: feature / control", lambda l: f"{l['sc9_attribution_rule']['value']['median_drop_feature']:.3f} / {l['sc9_attribution_rule']['value']['median_drop_control']:.3f}", "-", "sc9_attribution_rule")
    row("SC9 top-1 flips: feature / control", lambda l: f"{_pct(l['sc9_attribution_rule']['value']['flip_rate_feature'])} / {_pct(l['sc9_attribution_rule']['value']['flip_rate_control'])}", "-", "sc9_attribution_rule")
    row("SC9 old top-mass rule: share; margin", lambda l: f"{_pct(l['sc9_top_mass_rule']['value']['share_feature_beats_control'])}; {l['sc9_top_mass_rule']['value']['median_margin']:.4f}", "(replaced)", "sc9_top_mass_rule")
    row("SC12 Map change; Fine-only coverage", lambda l: f"{_pct(l['sc12']['value']['map_change_median'])}; {_pct(l['sc12']['value']['fine_only_coverage_median'])}", ">= 30%; >= 10%", "sc12")
    row("SC13 top-1 agreement, COCO / Open Images", lambda l: f"{_pct(l['sc13']['value']['coco'])} / {_pct(l['sc13']['value']['openimages'])}", ">= 85%", "sc13")
    row("Slot overflow mass at 26/15/7 (G0 / G1 / G2)", lambda l: " / ".join(_pct(g["overflow_mass_share"]) for g in l["slot_overflow_contract2_openimages"]["value"]), "accepted (ADR-049)", "slot_overflow_contract2_openimages")
    row("Labelled features / eligible", lambda l: f"{l['labelling']['value']['labelled']:,} / {l['labelling']['value']['eligible']:,}", "-", "labelling")
    row("Shown labels at confidence 0.6875 / 0.75 / 0.8125", lambda l: " / ".join(f"{v:,}" for v in l["labelling"]["value"]["shown_at_threshold"].values()), "catalog uses 0.75", "labelling")
    row("Mac encoder + top-k p50 / p95", lambda l: f"{l['mac_latency_ms']['value']['encoder_plus_topk_p50']:.2f} / {l['mac_latency_ms']['value']['encoder_plus_topk_p95']:.2f} ms", "proxy only", "mac_latency_ms")
    row("Mac tail (batch 3) p50", lambda l: f"{l['mac_latency_ms']['value']['tail_batch3_p50']:.2f} ms", "proxy only", "mac_latency_ms")
    other = numbers["project"]
    lines += ["", "## Project numbers", "", "| Number | Value | Source |", "|-|-|-|"]
    for key, item in other.items():
        lines.append(f"| {key.replace('_', ' ')} | {item['value']} | {item['source']} |")
    lines += ["", "## Figures", "",
              "![Explained variance per level](figures/ev-per-level.png)", "",
              "![SC9 drop distribution](figures/sc9-drop-distribution.png)", "",
              "![Feature frequency](figures/feature-frequency.png)", "",
              "Caveat (ADR-047): SC9 picks the ablated feature by its attribution to the predicted class, so it shows that a",
              "class-relevant feature matters more than a comparable one; the effect sizes are the informative part.", ""]
    return "\n".join(lines)
