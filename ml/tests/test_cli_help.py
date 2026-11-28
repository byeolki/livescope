import pytest

from livescope_ml.cli import W2_ONLY, build_parser, main

SUBCOMMANDS = ["extract", "train", "eval", "stats", "crops", "label", "score", "review", "causal",
               "zoom-check", "export", "bundle", "demo-image", "demo-candidates", "gallery"]


def test_help_lists_every_subcommand(capsys):
    with pytest.raises(SystemExit):
        build_parser().parse_args(["--help"])
    out = capsys.readouterr().out
    for name in SUBCOMMANDS:
        assert name in out


@pytest.mark.parametrize("name", sorted(W2_ONLY))
def test_w2_only_commands_exit_with_reason(name, capsys):
    assert main([name]) == 2
    assert "not implemented until w2" in capsys.readouterr().err


def test_export_flags(capsys):
    with pytest.raises(SystemExit):
        build_parser().parse_args(["export", "--help"])
    out = capsys.readouterr().out
    for flag in ("--stub", "--sae", "--parity", "--input-size", "--layer", "--out"):
        assert flag in out
