#!/bin/bash
# This folder and the app's names as one small file for a rented machine.
#   ./kit.sh NAMES.json OUT.tar.gz
set -euo pipefail
OUT=$(realpath -m "$2"); NAMES=$(realpath "$1")
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir "$T/kit"; cp *.py run.sh *.txt characters.json measured_writers.json README.md "$T/kit/"; cp "$NAMES" "$T/kit/names.json"
tar --owner=0 --group=0 --numeric-owner --mtime=@0 -C "$T" -czf "$OUT" kit
tar -tzf "$OUT"; sha256sum "$OUT"
