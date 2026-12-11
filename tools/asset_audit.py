#!/usr/bin/env python3
"""Refuse any file in a tree that is not text, or not on the allowlist.

  asset_audit.py DIR...      audit each folder (default: addons/)

The addons hold text only (scripts, scenes, resources, notes). A recording, capture, tape or image never ships, and a
binary file is refused even if an allowlist row names it. An allowlist row is `path<TAB>kind<TAB>provenance`, and only
self-made or CC0 files may be listed. Standard library only. Exit 0 clean, 1 findings.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ALLOWLIST = ROOT / "tools" / "asset-allowlist.tsv"
TEXT_SUFFIXES = {".gd", ".md", ".tscn", ".tres", ".cfg", ".txt", ".tsv"}
UID_SUFFIX = ".uid"
RECORDING_WORDS = re.compile(r"(tape|telemetry|capture|recording|screenshot|footage)", re.IGNORECASE)
RECORDING_SUFFIXES = {".json", ".zst", ".avi", ".mp4", ".png", ".jpg", ".jpeg", ".webp", ".exr", ".gif", ".webm"}


def allowlist() -> dict[str, tuple[str, str]]:
    rows = {}
    for number, line in enumerate(ALLOWLIST.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        cells = line.split("\t")
        if len(cells) != 3 or not cells[-1].strip():
            raise SystemExit(f"{ALLOWLIST.name}:{number}: a row needs path, kind and provenance")
        rows[cells[0]] = (cells[1], cells[2])
    return rows


def audit(tree: Path, allow: dict[str, tuple[str, str]]) -> list[str]:
    findings = []
    for path in sorted(p for p in tree.rglob("*") if p.is_file()):
        rel = str(path.relative_to(ROOT if ROOT in path.parents else tree)).replace(os.sep, "/")
        listed = rel in allow
        binary = b"\0" in path.read_bytes()
        is_source = path.suffix in TEXT_SUFFIXES or path.name.endswith(UID_SUFFIX)
        recording = path.suffix.lower() in RECORDING_SUFFIXES or (not is_source and bool(RECORDING_WORDS.search(path.name)))
        if recording:
            findings.append(f"{rel}: a recording, capture, image or tape never ships")
        elif binary:
            findings.append(f"{rel}: a binary file" + (" (an allowlist row cannot admit a binary)" if listed else ""))
        elif not listed and not is_source:
            findings.append(f"{rel}: file kind {path.suffix or '(none)'} is not text and not on the allowlist")
    return findings


def main() -> int:
    folders = [Path(a) for a in sys.argv[1:]] or [ROOT / "addons"]
    allow = allowlist()
    findings = [f for folder in folders for f in audit(folder.resolve(), allow)]
    for line in findings:
        print(f"asset-audit FINDING {line}")
    print(f"asset-audit {'OK' if not findings else 'FAILED'}: {len(findings)} finding(s)")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
