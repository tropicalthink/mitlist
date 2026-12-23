#!/usr/bin/env python3
"""Lines to train the scanner's reader on, all public or made here.

    python data.py WORK [--tiny]

Writes WORK/data/{train,val}.txt (path, tab, text) and the crops:

- GNHK, the authors' training split only (English phone photos, CC BY 4.0);
- ScaDS.AI German lines (CC BY 4.0), without the writers the bar measures on;
- drawn lines (drawn.py): shopping-list words and receipt rows in five
  languages, set in open fonts and worn like a phone photo of paper.

French, Spanish and Dutch handwriting exists only as drawn lines: nothing real
with a free licence was found.
"""

from __future__ import annotations

import collections
import csv
import io
import json
import os
import sys
import tarfile
import urllib.request
import zipfile
from pathlib import Path

from PIL import Image, ImageOps

import drawn

HERE = Path(__file__).resolve().parent
GNHK = "https://huggingface.co/datasets/staghado/GNHK-Dataset/resolve/main/GNHK-dataset.zip"
SCADS = (
    "https://zenodo.org/api/records/18301532/files/"
    "scadsai_german_handwriting_line_word_level_v01.tar.gz/content"
)


def get(url: str, dest: Path) -> Path:
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        part = dest.with_name(dest.name + ".part")
        request = urllib.request.Request(url, headers={"User-Agent": "research-script/1.0"})
        with urllib.request.urlopen(request, timeout=300) as r, part.open("wb") as out:
            while chunk := r.read(1 << 20):
                out.write(chunk)
        part.replace(dest)
    return dest


class Lines:
    def __init__(self, work: Path) -> None:
        self.root = work / "data"
        self.characters = set(json.loads((HERE / "characters.json").read_text(encoding="utf-8")))
        self.files: dict[str, list[str]] = {"train": [], "val": []}

    def add(self, split: str, name: str, image: Image.Image, text: str) -> None:
        text = " ".join(text.split())
        if not text or any(c != " " and c not in self.characters for c in text):
            return
        path = self.root / split / f"{name}.jpg"
        path.parent.mkdir(parents=True, exist_ok=True)
        image.convert("RGB").save(path, quality=90)
        self.files[split].append(f"{path.relative_to(self.root)}\t{text}")

    def close(self) -> None:
        for split, rows in self.files.items():
            if split == "train":
                # About 14,000 real lines among 300,000 drawn ones: seen six times as often.
                rows += [r for r in rows if r.split("/")[1] in ("gnhk", "scads")] * 5
            (self.root / f"{split}.txt").write_text("\n".join(rows) + "\n", encoding="utf-8")
            print(split, len(rows), "lines")


def gnhk(work: Path, lines: Lines) -> None:
    train = work / "raw" / "gnhk_train.zip"
    if not train.exists():
        with zipfile.ZipFile(get(GNHK, work / "raw" / "gnhk.zip")) as z:
            inner = next(n for n in z.namelist() if n.endswith("train_data.zip"))
            with z.open(inner) as source, train.open("wb") as out:
                while chunk := source.read(1 << 20):
                    out.write(chunk)
    with zipfile.ZipFile(train) as z:
        names = {os.path.basename(n): n for n in z.namelist()}
        pages = sorted(n[:-5] for n in names if n.endswith(".json"))
        for number, page in enumerate(pages):
            rows = collections.defaultdict(list)
            for word in json.loads(z.read(names[f"{page}.json"])):
                rows[word["line_idx"]].append(word)
            with z.open(names[f"{page}.jpg"]) as source:
                photo = ImageOps.exif_transpose(Image.open(source)).convert("RGB")
            for index, words in rows.items():
                # %math%, %SC% and the like stand for ink nobody wrote out.
                if any(w["type"] != "H" or (w["text"].startswith("%") and len(w["text"]) > 2)
                       for w in words):
                    continue
                words.sort(key=lambda w: w["polygon"]["x0"] + w["polygon"]["x3"])
                xs = [w["polygon"][f"x{k}"] for w in words for k in range(4)]
                ys = [w["polygon"][f"y{k}"] for w in words for k in range(4)]
                pad = int((max(ys) - min(ys)) * 0.06)
                box = (max(0, min(xs) - pad), max(0, min(ys) - pad),
                       min(photo.width, max(xs) + pad), min(photo.height, max(ys) + pad))
                if box[2] - box[0] < 8 or box[3] - box[1] < 8:
                    continue
                crop = photo.crop(box)
                crop.thumbnail((4000, 96))
                lines.add("val" if number % 20 == 0 else "train", f"gnhk/{page}-{index}",
                          crop, " ".join(w["text"] for w in words))


def scads(work: Path, lines: Lines) -> None:
    measured = set(json.loads((HERE / "measured_writers.json").read_text())["scads"])
    archive = get(SCADS, work / "raw" / "scads.tar.gz")
    texts: dict[str, str] = {}
    with tarfile.open(archive) as tar:
        for member in tar:
            if os.path.basename(member.name) == "line_annotations.csv":
                table = io.StringIO(tar.extractfile(member).read().decode("utf-8"))
                texts = {os.path.basename(r["line_file"]): r["text"] for r in csv.DictReader(table)}
    with tarfile.open(archive) as tar:
        for member in tar:
            base = os.path.basename(member.name)
            if "/lines/" not in member.name or base not in texts or base[:4] in measured:
                continue
            image = Image.open(io.BytesIO(tar.extractfile(member).read())).convert("RGB")
            image.thumbnail((4000, 96))
            lines.add("val" if int(base[:4]) % 20 == 0 else "train", f"scads/{base[:-4]}",
                      image, texts[base])


def main() -> int:
    work, tiny = Path(sys.argv[1]), "--tiny" in sys.argv
    lines = Lines(work)
    if not tiny:
        gnhk(work, lines)
        scads(work, lines)
    drawn.draw(work, lines, 400 if tiny else 300_000, get)
    lines.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
