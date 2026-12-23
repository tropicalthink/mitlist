#!/usr/bin/env python3
"""Download the scanner files that are deliberately not in git.

    cd frontend && python tool/fetch_ocr_models.py          # before a phone build
    cd frontend && python tool/fetch_ocr_models.py --web    # before a web build

What it gets follows the one switch in lib/config/scan_config.dart (or
MITLIST_ONE_SCANNER=true/false in the environment, for a build that passes the
same --dart-define):

- off: a phone build gets the first scanner's two PP-OCRv6 graphs (~43 MB,
  release assets) in assets/models/ocr/; a web build has no scanner.
- on: the one scanner's models are in git (assets/models/scan/). A phone build
  needs nothing more, and the first scanner's graphs are removed so they do not
  end up in it. A web build gets ONNX Runtime Web in web/scan/.

Every file is checked against its SHA-256. Override the first scanner's
location with MITLIST_OCR_MODELS_URL (a base URL that serves the file names
listed below) or --base-url. Nothing else is needed: no auth, no extra
dependencies.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import sys
import urllib.request
from pathlib import Path

DEFAULT_BASE_URL = (
    os.environ.get("MITLIST_OCR_MODELS_URL")
    or "https://github.com/tropicalthink/mitlist/releases/download/ocr-models-v2"
)

# (published file name, destination relative to frontend/, size, sha256)
MODELS = [
    (
        "ppocrv6_small_det.inference.onnx",
        Path("assets/models/ocr/ppocrv6_small_det/inference.onnx"),
        5015840,
        "8794ecdfce7c638b9f8a170a86671027d877fb38010c002c60083d5ef6e88a86",
    ),
    (
        "ppocrv6_medium_rec.inference.onnx",
        Path("assets/models/ocr/ppocrv6_medium_rec/inference.onnx"),
        38384270,
        "02b1a2ca634e728af0e49c446f43d462b5c7e5abe0eb33caf078a7eb56021ade",
    ),
]


ORT_WEB = "https://cdn.jsdelivr.net/npm/onnxruntime-web@1.31.1/dist"
SCAN_RUNTIME = [
    (
        "ort.wasm.min.js",
        Path("web/scan/ort.wasm.min.js"),
        53796,
        "b8a78c408c40da65fdc8ba0846f7b2948e92a4c6d6b23cc8e4165e428ad95443",
    ),
    (
        "ort-wasm-simd-threaded.mjs",
        Path("web/scan/ort-wasm-simd-threaded.mjs"),
        24738,
        "30ed0b5cd1182ede931fea448afb567d4dc705ec957af09f108a2be5f770dac3",
    ),
    (
        "ort-wasm-simd-threaded.wasm",
        Path("web/scan/ort-wasm-simd-threaded.wasm"),
        14848852,
        "4b884c203b0fa48d057be3332c65513ff85aa3c5bddd6946acc0fab7ecda001d",
    ),
]


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, dest: Path) -> None:
    tmp = dest.with_suffix(dest.suffix + ".part")
    dest.parent.mkdir(parents=True, exist_ok=True)
    request = urllib.request.Request(url, headers={"User-Agent": "mitlist-fetch-ocr-models"})
    with urllib.request.urlopen(request) as response, tmp.open("wb") as out:
        total = response.length or 0
        done = 0
        for chunk in iter(lambda: response.read(1 << 20), b""):
            out.write(chunk)
            done += len(chunk)
            if total:
                print(f"\r  {dest.name}: {done * 100 // total:3d}%", end="", flush=True)
    print()
    tmp.replace(dest)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL)
    parser.add_argument("--force", action="store_true", help="re-download even if the file verifies")
    parser.add_argument("--web", action="store_true", help="for a web build")
    args = parser.parse_args()

    if not one_scanner():
        if args.web:
            print("the scanner in the browser is off (lib/config/scan_config.dart)")
            return 0
        return fetch_all(MODELS, args.base_url, args.force)
    if args.web:
        return fetch_all(SCAN_RUNTIME, ORT_WEB, args.force)
    for _, rel, _, _ in MODELS:
        old = Path(__file__).resolve().parent.parent / rel
        if old.exists():
            old.unlink()
            print(f"removed  {rel}: the one scanner replaces it")
    return 0


def one_scanner() -> bool:
    """Whether the build has the one scanner, as scan_config.dart decides."""
    said = os.environ.get("MITLIST_ONE_SCANNER", "")
    if said in ("true", "false"):
        return said == "true"
    config = Path(__file__).resolve().parent.parent / "lib/config/scan_config.dart"
    found = re.search(r"'MITLIST_ONE_SCANNER',\s*defaultValue:\s*(true|false)", config.read_text(encoding="utf-8"))
    if not found:
        raise SystemExit(f"{config}: no default for MITLIST_ONE_SCANNER")
    return found[1] == "true"


def fetch_all(models: list, base_url: str, force: bool) -> int:
    frontend_dir = Path(__file__).resolve().parent.parent
    failures = 0
    for name, rel, size, digest in models:
        dest = frontend_dir / rel
        if dest.exists() and not force and dest.stat().st_size == size and sha256_of(dest) == digest:
            print(f"ok       {rel}")
            continue
        url = f"{base_url.rstrip('/')}/{name}"
        print(f"fetching {rel}\n  from {url}")
        try:
            download(url, dest)
        except Exception as exc:  # noqa: BLE001 - report and keep going
            print(f"  FAILED: {exc}", file=sys.stderr)
            failures += 1
            continue
        actual = sha256_of(dest)
        if actual != digest:
            print(f"  FAILED: sha256 mismatch\n    want {digest}\n    got  {actual}", file=sys.stderr)
            dest.unlink(missing_ok=True)
            failures += 1
            continue
        print(f"verified {rel}")

    if failures:
        print(f"{failures} model(s) missing; the scanner will not work in this build.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
