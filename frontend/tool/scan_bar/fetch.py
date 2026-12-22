#!/usr/bin/env python3
"""Fetch the photos the scanner is measured on, into a cache outside the repo.

    python -I tool/scan_bar/fetch.py receipts      # 219 photos, ~440 MB, ~5 min
    python -I tool/scan_bar/fetch.py handwriting   # GNHK test split and ScaDS.AI lines

The repo holds only which photos, their answers and their licences
(test/fixtures/scan_bar/). The photos are for measuring: the receipt photos
(CC BY-SA) are never trained on. Requests go out at most one a second, under a
generic name, and nothing already in the cache is asked for again.
"""

from __future__ import annotations

import argparse
import collections
import csv
import io
import json
import os
import tarfile
import time
import urllib.request
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BAR = HERE.parent.parent / "test" / "fixtures" / "scan_bar"
CACHE = Path(os.environ.get("MITLIST_OCR_CACHE", Path.home() / ".cache" / "mitlist-ocr"))
AGENT = {"User-Agent": "research-script/1.0"}
GNHK = "https://huggingface.co/datasets/staghado/GNHK-Dataset/resolve/main/GNHK-dataset.zip"
SCADS = (
    "https://zenodo.org/api/records/18301532/files/"
    "scadsai_german_handwriting_line_word_level_v01.tar.gz/content"
)


def get(url: str, dest: Path) -> None:
    if dest.exists():
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_name(dest.name + ".part")
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120) as r:
        with part.open("wb") as out:
            while chunk := r.read(1 << 20):
                out.write(chunk)
    part.replace(dest)


class Remote(io.RawIOBase):
    """A file on a server read in ranges, so one folder of a big zip is enough."""

    def __init__(self, url: str) -> None:
        self.url, self.pos = url, 0
        with self._range(0, 0) as r:
            self.size = int(r.headers["Content-Range"].split("/")[1])

    def _range(self, a: int, b: int):
        headers = {**AGENT, "Range": f"bytes={a}-{b}"}
        return urllib.request.urlopen(urllib.request.Request(self.url, headers=headers), timeout=300)

    def seekable(self) -> bool:
        return True

    def readable(self) -> bool:
        return True

    def tell(self) -> int:
        return self.pos

    def seek(self, offset: int, whence: int = 0) -> int:
        self.pos = [0, self.pos, self.size][whence] + offset
        return self.pos

    def readinto(self, buffer) -> int:
        if self.pos >= self.size or not len(buffer):
            return 0
        with self._range(self.pos, min(self.size, self.pos + len(buffer)) - 1) as r:
            data = r.read()
        buffer[: len(data)] = data
        self.pos += len(data)
        return len(data)


def receipts() -> None:
    bar = json.loads((BAR / "receipts.json").read_text(encoding="utf-8"))
    listing = []
    for receipt in bar["receipts"]:
        dest = CACHE / "receipts" / "img" / f"{receipt['id']}.webp"
        if not dest.exists():
            get(bar["image_base"] + receipt["file"], dest)
            time.sleep(1.1)
        listing.append(str(dest))
    (CACHE / "receipts" / "bar.txt").write_text("\n".join(listing) + "\n")
    print(len(listing), "receipts in", CACHE / "receipts" / "img")


def handwriting() -> None:
    from PIL import Image, ImageOps

    sets = {s["id"]: s for s in json.loads((BAR / "handwriting.json").read_text())["sets"]}
    out = CACHE / "hand" / "lines"
    refs = []

    pages = CACHE / "hand" / "gnhk" / "test" / "test"
    wanted = set(sets["gnhk"]["tune"] + sets["gnhk"]["holdout"])
    if not all((pages / f"{p}.json").exists() for p in wanted):
        # The authors' zip holds one zip per split.
        with zipfile.ZipFile(io.BufferedReader(Remote(GNHK), 1 << 20)) as outer:
            name = next(n for n in outer.namelist() if n.endswith("test_data.zip"))
            inner = CACHE / "hand" / "gnhk" / "test_data.zip"
            inner.parent.mkdir(parents=True, exist_ok=True)
            with outer.open(name) as src, inner.open("wb") as dst:
                while chunk := src.read(1 << 20):
                    dst.write(chunk)
        with zipfile.ZipFile(inner) as z:
            for member in z.infolist():
                base = os.path.basename(member.filename)
                if base.rsplit(".", 1)[0] in wanted:
                    pages.mkdir(parents=True, exist_ok=True)
                    (pages / base).write_bytes(z.read(member))
        inner.unlink()
    (out / "gnhk").mkdir(parents=True, exist_ok=True)
    for page in sorted(wanted):
        lines = collections.defaultdict(list)
        for word in json.loads((pages / f"{page}.json").read_text(encoding="utf-8")):
            lines[word["line_idx"]].append(word)
        image = None
        for index, words in sorted(lines.items()):
            text = [w["text"] for w in words]
            # %math%, %SC% and the like stand for ink the authors did not write out.
            if any(t.startswith("%") and t.endswith("%") and len(t) > 2 for t in text):
                continue
            if any(w["type"] != "H" for w in words):
                continue
            words.sort(key=lambda w: (w["polygon"]["x0"] + w["polygon"]["x3"]) / 2)
            xs = [w["polygon"][f"x{k}"] for w in words for k in range(4)]
            ys = [w["polygon"][f"y{k}"] for w in words for k in range(4)]
            if image is None:
                image = ImageOps.exif_transpose(Image.open(pages / f"{page}.jpg")).convert("RGB")
            pad = int((max(ys) - min(ys)) * 0.06)
            box = (max(0, min(xs) - pad), max(0, min(ys) - pad),
                   min(image.width, max(xs) + pad), min(image.height, max(ys) + pad))
            if box[2] - box[0] < 8 or box[3] - box[1] < 8:
                continue
            crop = image.crop(box)
            if crop.height > 160:
                crop = crop.resize((max(1, round(crop.width * 160 / crop.height)), 160), Image.LANCZOS)
            line_id = f"{page}-{index:03d}"
            crop.save(out / "gnhk" / f"{line_id}.png")
            refs.append({"id": line_id, "page": page, "set": "gnhk",
                         "text": " ".join(w["text"] for w in words).strip()})

    archive = CACHE / "hand" / "scads" / "s.tar.gz"
    get(SCADS, archive)
    wanted = set(sets["scads"]["tune"] + sets["scads"]["holdout"])
    (out / "scads").mkdir(parents=True, exist_ok=True)
    images, rows = {}, []
    with tarfile.open(archive) as tar:
        for member in tar:
            base = os.path.basename(member.name)
            if base == "line_annotations.csv":
                text = tar.extractfile(member).read().decode("utf-8")
                rows = [r for r in csv.DictReader(io.StringIO(text)) if r["page_id"].zfill(4) in wanted]
            elif "/lines/" in member.name and member.isfile() and base[:4] in wanted:
                images[base] = tar.extractfile(member).read()
    for row in rows:
        page = row["page_id"].zfill(4)
        line_id = f"{page}-{int(row['line_idx']):03d}"
        image = Image.open(io.BytesIO(images[os.path.basename(row["line_file"])])).convert("RGB")
        image.save(out / "scads" / f"{line_id}.png")
        refs.append({"id": line_id, "page": page, "set": "scads", "text": row["text"]})

    (out / "refs.json").write_text(json.dumps(refs, ensure_ascii=False), encoding="utf-8")
    (out / "all.txt").write_text(
        "".join(f"{out / r['set'] / (r['id'] + '.png')}\n" for r in refs))
    print(collections.Counter(r["set"] for r in refs), "lines in", out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("what", choices=["receipts", "handwriting"])
    {"receipts": receipts, "handwriting": handwriting}[parser.parse_args().what]()
