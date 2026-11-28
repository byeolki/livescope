"""Stable, process-independent seeds derived from named parts (Python's hash() is salted per process)."""
import hashlib


def derive_seed(*parts: object) -> int:
    digest = hashlib.sha256("/".join(map(str, parts)).encode()).digest()
    return int.from_bytes(digest[:8], "little") & 0x7FFF_FFFF_FFFF_FFFF
