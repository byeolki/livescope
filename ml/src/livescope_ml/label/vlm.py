"""VLM labelling (design 03 section 8.2): prompts, strict JSON parsing with one retry, and the VLM boundary.
vLLM runs in its own environment (`vllm_runner.py`), reached through a JSONL file exchange."""
from __future__ import annotations

import json
import re
import subprocess
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Protocol

LABEL_PROMPT_HEAD = (
    "You are labelling one feature of a vision model. The 12 image crops below are the\n"
    "places where this feature is most active; the red box marks the exact spot.\n"
)
LABEL_PROMPT_FULL_IMAGES = "The second image shows 4 whole photos with the active region outlined.\n"
LABEL_PROMPT_TAIL = (
    "Find what the red-boxed regions have in common. Prefer a concrete visual concept\n"
    "(an object or object part, a material, a texture, a shape, a kind of scene element)\n"
    "over a whole-image topic.\n"
    "Reply with JSON only:\n"
    '{"label": "<noun phrase, 1-4 words, lowercase>",\n'
    ' "consistency": <1-5, how many crops clearly share it: 1 = none, 5 = all>}'
)
RETRY_REMINDER = "\nYour previous reply was not valid JSON in the required format. Reply with the JSON object only."
SCORE_PROMPT = ('Which numbered crops show {label} inside the red box? Reply with JSON: {{"matches": [numbers]}}')
LABEL_MAX_TOKENS = 48
SCORE_MAX_TOKENS = 64
MAX_LABEL_WORDS = 4


MARKER_NOTE = ("\nThe red box is only a location marker we drew; it is not part of the photos. Describe what is inside"
               " the box, never the box itself.")
MARKER_LABEL = re.compile(r"\bred\b.*\b(square|box|rectangle|frame|outline|marker|border|highlight)|"
                          r"\b(square|box|rectangle)\s+(marker|outline|overlay|highlight|border)\b")


def label_prompt(with_full_images: bool, marker_note: bool = False) -> str:
    prompt = LABEL_PROMPT_HEAD + (LABEL_PROMPT_FULL_IMAGES if with_full_images else "") + LABEL_PROMPT_TAIL
    return prompt + MARKER_NOTE if marker_note else prompt


def describes_marker(label: str) -> bool:
    """True when the VLM labelled our red location box instead of the content."""
    return bool(MARKER_LABEL.search(label))


@dataclass(frozen=True)
class Request:
    id: str
    images: tuple[str, ...]
    prompt: str
    max_tokens: int


class VLM(Protocol):
    def generate(self, requests: Sequence[Request]) -> dict[str, str]: ...


def _json_object(text: str) -> dict | None:
    """The reply must be one JSON object; a surrounding ```json fence is the only tolerated wrapper."""
    stripped = text.strip()
    fenced = re.fullmatch(r"```(?:json)?\s*(.*?)\s*```", stripped, flags=re.S)
    if fenced:
        stripped = fenced.group(1)
    try:
        value = json.loads(stripped)
    except json.JSONDecodeError:
        return None
    return value if isinstance(value, dict) else None


def parse_label(text: str) -> tuple[str, int] | None:
    obj = _json_object(text)
    if obj is None or set(obj) != {"label", "consistency"}:
        return None
    label, consistency = obj["label"], obj["consistency"]
    if not isinstance(label, str) or not isinstance(consistency, int) or isinstance(consistency, bool):
        return None
    label = " ".join(label.strip().lower().split())
    if not label or len(label.split()) > MAX_LABEL_WORDS or not 1 <= consistency <= 5:
        return None
    return label, consistency


def parse_matches(text: str, n: int = 16) -> set[int] | None:
    obj = _json_object(text)
    if obj is None or set(obj) != {"matches"} or not isinstance(obj["matches"], list):
        return None
    matches = obj["matches"]
    if not all(isinstance(m, int) and not isinstance(m, bool) and 1 <= m <= n for m in matches):
        return None
    return set(matches)


@dataclass
class RetryResult:
    parsed: dict[str, object] = field(default_factory=dict)
    raw: dict[str, list[str]] = field(default_factory=dict)
    failed: list[str] = field(default_factory=list)
    retried: int = 0


def generate_with_retry(vlm: VLM, requests: Sequence[Request], parse: Callable[[str], object | None]) -> RetryResult:
    """One pass, then one retry (prompt + reminder) for every reply that did not parse; failures are listed."""
    result = RetryResult()
    replies = vlm.generate(requests)
    retry = []
    for req in requests:
        text = replies.get(req.id, "")
        result.raw[req.id] = [text]
        value = parse(text)
        if value is None:
            retry.append(Request(req.id, req.images, req.prompt + RETRY_REMINDER, req.max_tokens))
        else:
            result.parsed[req.id] = value
    result.retried = len(retry)
    if retry:
        replies = vlm.generate(retry)
        for req in retry:
            text = replies.get(req.id, "")
            result.raw[req.id].append(text)
            value = parse(text)
            if value is None:
                result.failed.append(req.id)
            else:
                result.parsed[req.id] = value
    return result


class SubprocessVLM:
    """Runs `vllm_runner.py` with the vLLM environment's Python on a JSONL batch (temperature 0)."""

    def __init__(self, python: Path, model: Path, work_dir: Path, extra_args: Sequence[str] = ()):
        self.python, self.model, self.work_dir, self.extra_args = python, model, work_dir, list(extra_args)
        self.calls = 0

    def generate(self, requests: Sequence[Request]) -> dict[str, str]:
        self.work_dir.mkdir(parents=True, exist_ok=True)
        self.calls += 1
        inp = self.work_dir / f"requests-{self.calls:03d}.jsonl"
        out = self.work_dir / f"replies-{self.calls:03d}.jsonl"
        with inp.open("w") as f:
            for r in requests:
                f.write(json.dumps({"id": r.id, "images": list(r.images), "prompt": r.prompt,
                                    "max_tokens": r.max_tokens}) + "\n")
        runner = Path(__file__).with_name("vllm_runner.py")
        subprocess.run([str(self.python), str(runner), "--model", str(self.model), "--requests", str(inp),
                        "--out", str(out), *self.extra_args], check=True)
        replies = {}
        for line in out.read_text().splitlines():
            row = json.loads(line)
            replies[row["id"]] = row["text"]
        return replies
