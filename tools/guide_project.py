#!/usr/bin/env python3
"""Build the project the START_GUIDE describes, from the guide's own code blocks, so the guide cannot drift from the product.

  guide_project.py DIR   writes DIR/project.godot, the host and adapter scripts and scene, and the scenario the guide shows
                         (the guide's addons are not copied: the caller puts addons/ beside them)

A fenced block whose first line is `# res://<path>` is written to that path; the one `json` block is the scenario. Exit 1 if the
guide holds no host, no adapter or no scenario. Standard library only.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FENCE = re.compile(r"```(\w*)\n(.*?)```", re.S)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    out = Path(sys.argv[1])
    written: list[str] = []
    for kind, body in FENCE.findall((ROOT / "docs" / "START_GUIDE.md").read_text(encoding="utf-8")):
        first = body.split("\n", 1)[0]
        if kind == "gdscript" and first.startswith("# res://"):
            target = out / first[len("# res://"):].strip()
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(body.split("\n", 1)[1], encoding="utf-8")
            written.append(str(target.relative_to(out)))
        elif kind == "json":
            target = out / "scenarios" / "hold_right.scenario.json"
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(body, encoding="utf-8")
            written.append(str(target.relative_to(out)))
    needed = {"host/my_host.gd", "host/my_adapter.gd", "scenarios/hold_right.scenario.json"}
    if not needed <= set(written):
        print(f"guide_project: the guide is missing {sorted(needed - set(written))}", file=sys.stderr)
        return 1
    (out / "host" / "my_host.tscn").write_text(
        '[gd_scene format=3]\n\n[ext_resource type="Script" path="res://host/my_host.gd" id="1_host"]\n\n'
        '[node name="MyHost" type="Node"]\nscript = ExtResource("1_host")\n', encoding="utf-8")
    (out / "project.godot").write_text(
        "config_version=5\n\n[application]\n\nconfig/name=\"Guide Project\"\n\n[gateri_replay]\n\n"
        "host_scene=\"res://host/my_host.tscn\"\n\n[physics]\n\ncommon/physics_ticks_per_second=60\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
