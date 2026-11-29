import re
from pathlib import Path

import pytest

from livescope_ml.cli import W2_ONLY, build_parser, main

SUBCOMMANDS = ["results", "readout", "extract", "train", "eval", "stats", "crops", "label", "score", "review", "causal",
               "zoom-check", "export", "bundle", "demo-image", "demo-candidates", "gallery"]
README = Path(__file__).resolve().parents[1] / "README.md"
SCRIPTS = sorted((Path(__file__).resolve().parents[1] / "scripts").glob("*.sh"))


def subcommand_help(capsys, name: str) -> str:
    with pytest.raises(SystemExit):
        build_parser().parse_args([name, "--help"])
    return capsys.readouterr().out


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


def runbook_invocations() -> list[tuple[str, list[str]]]:
    """(subcommand, flags) for every `livescope <subcommand> ...` line inside the README's code blocks."""
    text = README.read_text()
    blocks = re.findall(r"```bash\n(.*?)```", text, flags=re.S) + [p.read_text() for p in SCRIPTS]
    found = []
    for block in blocks:
        for line in block.replace("\\\n", " ").splitlines():
            match = re.search(r"(?:\blivescope|\$LS) ([a-z][a-z-]*)(.*)", line)
            if match:
                found.append((match.group(1), re.findall(r"(?<![\w-])(--[a-z][a-z0-9-]*)", match.group(2))))
    return found


def test_runbook_has_commands():
    commands = {name for name, _ in runbook_invocations()}
    assert {"extract", "train", "eval", "stats", "crops", "causal", "zoom-check", "export", "review", "bundle",
            "demo-image"} <= commands


@pytest.mark.parametrize("name,flags", runbook_invocations())
def test_runbook_commands_and_flags_match_help(name, flags, capsys):
    assert name in SUBCOMMANDS, f"unknown subcommand in README: {name}"
    out = subcommand_help(capsys, name)
    for flag in flags:
        assert re.search(rf"(?<![\w-]){re.escape(flag)}\b", out), f"README uses {name} {flag}, not in --help"
