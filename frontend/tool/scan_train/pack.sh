#!/bin/bash
# The kit as one file for a rented machine: nothing but this folder and the
# answers of the public receipts in the tune half (ids, no holdout answers).
set -euo pipefail
cd "$(dirname "$0")"
OUT=$(realpath -m "${1:?where to write the .tar.gz}")
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir "$T/kit"; cp *.py *.sh *.txt *.json README.md "$T/kit/"
python3 - "$T/kit/trusted.json" <<'E'
import json, sys
bar = json.load(open("../../test/fixtures/scan_bar/receipts.json"))["receipts"]
json.dump({
    "about": "Open Prices receipts, CC BY-SA 4.0, answers written by eye. measured: never train on these.",
    "measured": [r["id"] for r in bar],
    "receipts": [{"id": r["id"], "file": r["file"], "lines": r["lines"]}
                 for r in bar if r["split"] == "tune" and r["complete"]],
}, open(sys.argv[1], "w"), ensure_ascii=False)
E
tar --owner=0 --group=0 --numeric-owner --mtime=@0 -C "$T" -czf "$OUT" kit
tar -tzf "$OUT"
