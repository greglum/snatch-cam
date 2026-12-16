#!/usr/bin/env python3
"""Reads CHANGELOG.md ("## 0.3.0 — 2026-12-15" headings).
usage: changelog.py notes VERSION     that version's notes, as Markdown (exit 1 if there are none)
"""
import pathlib, re, sys

def versions(text):
    """[(version, date or None, markdown)], newest first."""
    out = []
    for part in re.split(r"(?m)^## ", text)[1:]:
        head, _, body = part.partition("\n")
        m = re.match(r"(\d+\.\d+\.\d+)(?:\s+—\s+(\S+))?\s*$", head)
        if m:
            out.append((m[1], m[2], body.strip()))
    return out

if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] != "notes":
        sys.exit(__doc__)
    found = [b for v, _, b in versions((pathlib.Path(__file__).parent.parent / "CHANGELOG.md").read_text()) if v == sys.argv[2]]
    if not found or not found[0]:
        sys.exit(f"CHANGELOG.md has no notes for {sys.argv[2]}")
    print(found[0])
