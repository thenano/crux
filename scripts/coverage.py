#!/usr/bin/env python3
"""Fail unless every line in CruxKit/Sources is covered. Usage: coverage.py <codecov.json> <exclusions>"""
import json, sys, pathlib

report, exclusions = sys.argv[1], pathlib.Path(sys.argv[2])
skip = [l.strip() for l in exclusions.read_text().splitlines() if l.strip() and not l.startswith("#")] if exclusions.exists() else []
files = [f for f in json.load(open(report))["data"][0]["files"]
         if "/Sources/" in f["filename"] and not any(s in f["filename"] for s in skip)]
missed = [(f["filename"].split("/Sources/")[1], f["summary"]["lines"]) for f in files if f["summary"]["lines"]["covered"] < f["summary"]["lines"]["count"]]
total = sum(f["summary"]["lines"]["count"] for f in files)
covered = sum(f["summary"]["lines"]["covered"] for f in files)
pct = 100 * covered / total if total else 100
for name, l in missed:
    print(f"  {name}: {l['covered']}/{l['count']} lines")
print(f"coverage {pct:.2f}% ({covered}/{total} lines, {len(files)} files)")
sys.exit(1 if missed else 0)
