"""Locate the exported stub set for contract and parity tests (skips cleanly when it was not exported)."""
import os
from pathlib import Path

import pytest

from livescope_ml.paths import shared_artifacts_dir


def stub_dir() -> Path:
    path = Path(os.environ.get("LIVESCOPE_STUB_DIR", shared_artifacts_dir() / "stub"))
    if not (path / "LiveScopeEncoder.mlpackage").exists():
        pytest.skip(f"no stub set at {path}; run `uv run livescope export --stub` first")
    return path
