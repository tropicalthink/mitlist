#!/usr/bin/env python3
"""Fetches what a training needs, once, each file checked against data.txt.

    python -I fetch.py WORK [NAME ...]        # all, or the files whose names begin so

"fonts" is a name too. Goes on where a broken download stopped, gives up on a
silent line after 30 seconds, and does nothing for files that are there.
"""

import concurrent.futures
import hashlib
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
AGENT = {"User-Agent": "research-script/1.0"}


def rows():
    for row in (HERE / "data.txt").read_text().splitlines():
        if row and row[0] != "#":
            sha, size, name, url = row.split()
            yield sha, int(size), name, url


def fetch(raw: Path, sha: str, size: int, name: str, url: str) -> str:
    out = raw / name
    if out.exists() and out.stat().st_size == size:
        return f"{name}: there"
    part, began = raw / f"{name}.part", time.time()
    for attempt in range(12):
        have = part.stat().st_size if part.exists() else 0
        if have >= size:
            break
        try:
            ask = urllib.request.Request(url, headers={**AGENT, "Range": f"bytes={have}-"})
            with urllib.request.urlopen(ask, timeout=30) as answer:
                with part.open("ab" if answer.status == 206 else "wb") as file:
                    while chunk := answer.read(1 << 20):
                        file.write(chunk)
        except OSError as error:
            print(f"{name}: {error}, again", flush=True)
            time.sleep(min(30, 2 ** attempt))
    with part.open("rb") as file:
        found = hashlib.file_digest(file, "sha256").hexdigest()
    if found != sha:
        part.unlink()
        raise SystemExit(f"{name}: not the file we know ({found})")
    part.rename(out)
    return f"{name}: {size / 1e6:.0f} MB in {time.time() - began:.0f} s"


def fonts(work: Path) -> None:
    """The files of fonts.txt out of github.com/google/fonts, and nothing else of it."""
    want = [row.split() for row in (HERE / "fonts.txt").read_text().splitlines() if row.strip() and row[0] != "#"]
    missing = [(kind, name) for kind, name in want if not (work / "fonts" / kind / name).exists()]
    if not missing:
        return
    repo = work / "google-fonts"
    git = ["git", "-C", str(repo)]
    if not (repo / ".git").exists():
        subprocess.run(["git", "clone", "-q", "--depth", "1", "--filter=blob:none", "--no-checkout",
                        "https://github.com/google/fonts", str(repo)], check=True, timeout=300)
    tree = subprocess.run([*git, "ls-tree", "-r", "--name-only", "HEAD"], check=True, capture_output=True, text=True).stdout
    at = {}
    for path in tree.splitlines():
        at.setdefault(path.rsplit("/", 1)[-1], path)
    found = [(kind, name, at[name]) for kind, name in missing if name in at]
    subprocess.run([*git, "checkout", "-q", "HEAD", "--", *(path for *_, path in found)], check=True, timeout=600)
    for kind, name, path in found:
        (work / "fonts" / kind).mkdir(parents=True, exist_ok=True)
        (repo / path).rename(work / "fonts" / kind / name)
    print(f"fonts: {len(found)} of {len(missing)}", flush=True)
    if len(found) < len(missing) * 0.9:
        raise SystemExit("too many fonts are gone")


def main() -> int:
    work, names = Path(sys.argv[1]).resolve(), tuple(sys.argv[2:])
    raw = work / "raw"
    raw.mkdir(parents=True, exist_ok=True)
    if not names or "fonts" in names:
        fonts(work)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        jobs = [pool.submit(fetch, raw, *row) for row in rows() if not names or row[2].startswith(names)]
        for job in concurrent.futures.as_completed(jobs):
            print(job.result(), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
