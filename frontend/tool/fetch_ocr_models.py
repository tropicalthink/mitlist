#!/usr/bin/env python3
"""Download the on-device OCR models that are deliberately not in git.

The two PP-OCRv6 ONNX graphs (~43 MB together, weights stored as float16 by
tool/compact_ocr_models.py) are published as release
assets rather than committed, so clones stay small. This script fetches them
into frontend/assets/models/ocr/ and verifies their SHA-256 before the build
bundles them. Run it once after cloning and again whenever MODELS change.

    cd frontend && python tool/fetch_ocr_models.py

With --one-scanner it gets the one small scanner for phones and browsers
instead (~7 MB, lib/config/scan_config.dart): its two models, from
MITLIST_SCAN_MODELS_URL or made here from PaddlePaddle's published ones
(tool/make_scan_models.py), and ONNX Runtime Web for the browser.

Override the download location with MITLIST_OCR_MODELS_URL (a base URL that
serves the file names listed below) or --base-url. Nothing else is needed:
no auth, no extra dependencies.
"""

from __future__ import annotations

import argparse
import hashlib
import os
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


SCAN_MODELS = [
    (
        "detector.onnx",
        Path("assets/models/scan/detector.onnx"),
        956799,
        "fe59fe75cef324b6938164d8959076f4026bd7084b5d64d3fe96b16ecf8d24cc",
    ),
    (
        "recognizer.onnx",
        Path("assets/models/scan/recognizer.onnx"),
        6231400,
        "6f03e82646eec4ecf921aee660ff06df1baecf2975f287959e463cfd8677af99",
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
    parser.add_argument("--one-scanner", action="store_true", help="the one small scanner's files instead")
    args = parser.parse_args()

    if args.one_scanner:
        return fetch_one_scanner(args.force)
    return fetch_all(MODELS, args.base_url, args.force)


def fetch_one_scanner(force: bool) -> int:
    base = os.environ.get("MITLIST_SCAN_MODELS_URL")
    if base:
        failed = fetch_all(SCAN_MODELS, base, force)
    else:
        frontend_dir = Path(__file__).resolve().parent.parent
        if force or any(
            not (frontend_dir / rel).exists() or sha256_of(frontend_dir / rel) != digest
            for _, rel, _, digest in SCAN_MODELS
        ):
            import subprocess

            subprocess.run(
                [sys.executable, str(frontend_dir / "tool/make_scan_models.py"),
                 str(frontend_dir / "assets/models/scan")],
                check=True,
            )
        # Checks what is there now; nothing is downloaded when it matches.
        failed = fetch_all(SCAN_MODELS, "file:///nonexistent", False)
    return fetch_all(SCAN_RUNTIME, ORT_WEB, force) or failed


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
