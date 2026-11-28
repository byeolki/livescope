import hashlib

from torchvision.models import ResNet50_Weights

from livescope_ml.data.synsets import TSV_PATH, display_names, load_synsets

# Recorded in docs/plans/livescope-w1-ml.report.md (ADR-041); changing the TSV must change this on purpose.
TSV_SHA256 = "61e6bf481c37ad44d3860aa1a1da7caf836c6dc10854b5baab766e3343e94781"


def test_tsv_hash_is_pinned():
    assert hashlib.sha256(TSV_PATH.read_bytes()).hexdigest() == TSV_SHA256


def test_sorted_wnids_and_endpoints():
    rows = load_synsets()
    wnids = [w for w, _ in rows]
    assert wnids == sorted(wnids) and len(set(wnids)) == 1000
    assert rows[0] == ("n01440764", "tench")
    assert rows[999] == ("n15075141", "toilet_tissue")


def test_names_cross_checked_against_torchvision():
    ours = [n.lower() for n in display_names()]
    theirs = [n.lower() for n in ResNet50_Weights.IMAGENET1K_V1.meta["categories"]]
    assert len(theirs) == 1000
    # The two lists use different lemma choices for some synsets (e.g. duplicates like "crane"); the order
    # check is that the overwhelming majority agree index by index, which a shifted list would never do.
    agree = sum(a == b for a, b in zip(ours, theirs))
    assert agree >= 990, agree
    assert ours[0] == theirs[0] == "tench" and ours[999] == theirs[999] == "toilet tissue"
