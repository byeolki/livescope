"""Filesystem locations shared by the CLI and tests."""
import os
import subprocess
from pathlib import Path

ML_ROOT = Path(__file__).resolve().parents[2]
CACHE_DIR = ML_ROOT / ".cache"


def torch_home() -> Path:
    """Weights live under ml/.cache/torch so the ~90 MB download happens once per checkout."""
    path = Path(os.environ.get("TORCH_HOME", CACHE_DIR / "torch"))
    os.environ["TORCH_HOME"] = str(path)
    return path


def shared_artifacts_dir() -> Path:
    """The main checkout's gitignored artifacts/ (ADR-042), resolved the same way from any worktree."""
    common = subprocess.run(
        ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
        cwd=ML_ROOT, check=True, capture_output=True, text=True,
    ).stdout.strip()
    return Path(common).parent / "artifacts"


def git_short_commit() -> str:
    result = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ML_ROOT, capture_output=True, text=True)
    return result.stdout.strip() or "unknown"
