#!/usr/bin/env python3
"""Packs the real handwriting the reader trains on, but for SSL-HWD (hands.py).

    python -I pack.py WORK [gnhk scads aida cross german]

Reads the downloads in WORK/raw (see README.md), each source in a process of
its own, and writes WORK/pack/{train,val}-SOURCE.{bin,json}: pictures one after
another, and for each its place, text, source, writer and whether it is a whole
line or one word.

- gnhk, the authors' training split (CC BY 4.0): English, phone photos;
- scads, ScaDS.AI German (CC BY 4.0), without the writers the bar measures;
- aida (MIT): letters from Finnish business archives, five languages;
- cross, crossed-out words (Wahlin et al., CC BY 4.0): twelve writers, five pens;
- german, fhswf/german_handwriting (AFL 3.0): notes from school and university.
"""

import collections
import csv
import io
import json
import math
import multiprocessing
import os
import random
import sys
import tarfile
import zipfile
from pathlib import Path

import numpy as np
import pyarrow.parquet as pq
from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
HEIGHT = 64


class Pack:
    def __init__(self, work: Path, name: str) -> None:
        self.root, self.name = work / "pack", name
        self.root.mkdir(exist_ok=True)
        self.characters = set(json.loads((HERE / "characters.json").read_text(encoding="utf-8")))
        self.files = {s: (self.root / f"{s}-{name}.bin").open("wb") for s in ("train", "val")}
        self.rows: dict[str, list] = {"train": [], "val": []}

    def add(self, split: str, kind: str, source: str, writer: str, image: Image.Image, text: str) -> None:
        text = " ".join((text or "").split())
        if not text or any(c != " " and c not in self.characters for c in text):
            return
        if image.width < 6 or image.height < 6 or image.width > 45 * image.height:
            return
        if image.height > HEIGHT:
            image = image.resize((max(6, round(image.width * HEIGHT / image.height)), HEIGHT), Image.LANCZOS)
        data = io.BytesIO()
        image.convert("RGB").save(data, "JPEG", quality=92)
        out = self.files[split]
        self.rows[split].append([out.tell(), len(data.getvalue()), kind, source, writer, text])
        out.write(data.getvalue())

    def close(self) -> None:
        for split, rows in self.rows.items():
            self.files[split].close()
            # Under its own name only when it is whole: a training may be looking.
            part = self.root / f"{self.name}.part"
            part.write_text(json.dumps(rows, ensure_ascii=False), encoding="utf-8")
            part.rename(self.root / f"{split}-{self.name}.json")
            print(split, dict(collections.Counter((r[3], r[2]) for r in rows)), len({r[4] for r in rows}), "writers", flush=True)


def boxed(photo: Image.Image, words: list, pad: float) -> Image.Image:
    xs = [w["polygon"][f"x{k}"] for w in words for k in range(4)]
    ys = [w["polygon"][f"y{k}"] for w in words for k in range(4)]
    p = int((max(ys) - min(ys)) * pad)
    return photo.crop((max(0, min(xs) - p), max(0, min(ys) - p),
                       min(photo.width, max(xs) + p), min(photo.height, max(ys) + p)))


def cut(photo: Image.Image, words: list) -> Image.Image:
    """A few words cut out along their own slant, with whatever of the rows around it falls into
    the box: what the app's detector hands to the reader."""
    ps = [[(w["polygon"][f"x{k}"], w["polygon"][f"y{k}"]) for k in range(4)] for w in words]
    middles = [(sum(x for x, _ in p) / 4, sum(y for _, y in p) / 4) for p in ps]
    if len(words) > 1:
        (x0, y0), (x1, y1) = middles[0], middles[-1]
        angle = math.atan2(y1 - y0, x1 - x0)
    else:
        q = ps[0]
        # The corners go round from the top left: the top edge and the bottom one.
        angle = math.atan2(q[1][1] - q[0][1] + q[2][1] - q[3][1], q[1][0] - q[0][0] + q[2][0] - q[3][0])
    if abs(angle) > 0.6:
        angle = 0.0
    c, s = math.cos(angle), math.sin(angle)
    us = [x * c + y * s for p in ps for x, y in p]
    vs = [-x * s + y * c for p in ps for x, y in p]
    air = (max(vs) - min(vs)) * 0.08
    left, right, top, bottom = min(us) - air / 2, max(us) + air / 2, min(vs) - air, max(vs) + air
    corner = lambda u, v: (u * c - v * s, u * s + v * c)
    quad = [*corner(left, top), *corner(left, bottom), *corner(right, bottom), *corner(right, top)]
    height = min(HEIGHT, max(6, round(bottom - top)))
    size = (max(6, round((right - left) * height / (bottom - top))), height)
    # Halve first: a quad samples single pixels.
    x0, x1 = max(0, int(min(quad[::2]))), min(photo.width, int(max(quad[::2])) + 1)
    y0, y1 = max(0, int(min(quad[1::2]))), min(photo.height, int(max(quad[1::2])) + 1)
    part, shrink = photo.crop((x0, y0, x1, y1)), max(1, int((bottom - top) / HEIGHT))
    if shrink > 1:
        part = part.reduce(shrink)
    quad = [(q - (y0 if i % 2 else x0)) / shrink for i, q in enumerate(quad)]
    return part.transform(size, Image.QUAD, quad, resample=Image.BILINEAR)


def gnhk(work: Path, pack: Pack) -> None:
    train = work / "raw" / "gnhk_train.zip"
    if not train.exists():
        with zipfile.ZipFile(work / "raw" / "gnhk.zip") as z:
            inner = next(n for n in z.namelist() if n.endswith("train_data.zip"))
            with z.open(inner) as source, train.open("wb") as out:
                while chunk := source.read(1 << 20):
                    out.write(chunk)
    rng = random.Random(7)
    with zipfile.ZipFile(train) as z:
        names = {os.path.basename(n): n for n in z.namelist()}
        for number, page in enumerate(sorted(n[:-5] for n in names if n.endswith(".json"))):
            split = "val" if number % 20 == 0 else "train"
            rows = collections.defaultdict(list)
            for word in json.loads(z.read(names[f"{page}.json"])):
                rows[word["line_idx"]].append(word)
            with z.open(names[f"{page}.jpg"]) as source:
                photo = ImageOps.exif_transpose(Image.open(source)).convert("RGB")
            for words in rows.values():
                # %math%, %SC% and the like stand for ink nobody wrote out.
                words.sort(key=lambda w: w["polygon"]["x0"] + w["polygon"]["x3"])
                bad = [w["type"] != "H" or (w["text"].startswith("%") and len(w["text"]) > 2) for w in words]
                if not any(bad):
                    pack.add(split, "line", "gnhk", page, boxed(photo, words, 0.06), " ".join(w["text"] for w in words))
                for size in (1, 2, 3):
                    for i in range(0, len(words) - size + 1):
                        if any(bad[i:i + size]) or rng.random() > {1: 0.5, 2: 1, 3: 0.6}[size] * (1 if split == "train" else 0.2):
                            continue
                        some = words[i:i + size]
                        text = " ".join(w["text"] for w in some)
                        if sum(ch.isalnum() for ch in text) > 1:
                            pack.add(split, "phrase", "gnhk", page, cut(photo, some), text)
                if split == "train":
                    for word in words:
                        if word["type"] == "H" and not word["text"].startswith("%"):
                            pack.add(split, "word", "gnhk", page, boxed(photo, [word], 0.04), word["text"])


def scads(work: Path, pack: Pack) -> None:
    measured = set(json.loads((HERE / "measured_writers.json").read_text())["scads"])
    texts: dict[str, str] = {}
    with tarfile.open(work / "raw" / "scads.tar.gz") as tar:
        held = []
        for member in tar:
            base = os.path.basename(member.name)
            if base in ("line_annotations.csv", "word_annotations.csv"):
                for r in csv.DictReader(io.StringIO(tar.extractfile(member).read().decode("utf-8"))):
                    texts[r.get("line_file") if base[0] == "l" else r["word_file"]] = r["text"]
            elif base.endswith(".png") and base[:4] not in measured:
                held.append((base, "/lines/" in member.name, tar.extractfile(member).read()))
    for base, line, data in held:
        split = "val" if int(base[:4]) % 20 == 0 else "train"
        if base in texts and (line or split == "train"):
            pack.add(split, "line" if line else "word", "scads", base[:4], Image.open(io.BytesIO(data)).convert("RGB"), texts[base])


def parquet(path: Path):
    for batch in pq.ParquetFile(path).iter_batches(256):
        yield from batch.to_pylist()


def aida(work: Path, pack: Pack) -> None:
    for split, limit in (("train", 10**9), ("validation", 400)):
        for i, row in enumerate(parquet(work / "raw" / f"aida-{split}.parquet")):
            if i >= limit:
                break
            pack.add("train" if split == "train" else "val", "line", "aida", row["file_name"].rsplit("_", 1)[0],
                     Image.open(io.BytesIO(row["image"]["bytes"])).convert("RGB"), row["text"])


def cross(work: Path, pack: Pack) -> None:
    for name, split, limit in (("train-0", "train", 10**9), ("train-1", "train", 10**9), ("validation", "val", 1500)):
        for i, row in enumerate(parquet(work / "raw" / f"cross-{name}.parquet")):
            if i >= limit:
                break
            # A scratched-out word is gone: teaching it would teach guessing.
            if row["label"] in ("scratch", "mix"):
                continue
            pack.add(split, "word", "cross", row["writing_tool"],
                     Image.open(io.BytesIO(row["image"]["bytes"])).convert("RGB"), row["text"])


def trimmed(image: Image.Image) -> Image.Image:
    """Without the empty paper round the words: many of these lines are mostly margin."""
    small = image.convert("L")
    shrink = max(1, small.height // 120)
    a = np.asarray(small.reduce(shrink), dtype=np.float32)
    dark = a < np.percentile(a, 60) - max(25, 0.35 * (np.percentile(a, 60) - a.min()))
    # A speck is not a letter, and a ruled line runs the whole way.
    rows, columns = dark.mean(1), dark.sum(0)
    dark[rows > 0.6] = False
    across, down = np.flatnonzero(columns > 1), np.flatnonzero(dark.sum(1) > 1)
    if len(across) < 4 or len(down) < 4:
        return image
    air = 0.12 * (down[-1] - down[0])
    return image.crop((max(0, int((across[0] - air) * shrink)), max(0, int((down[0] - air) * shrink)),
                       min(image.width, int((across[-1] + 1 + air) * shrink)), min(image.height, int((down[-1] + 1 + air) * shrink))))


def german(work: Path, pack: Pack) -> None:
    """Fifteen people, not told apart: every file stands for one. The end of the last is kept back."""
    paths = sorted((work / "raw").glob("german-*.parquet"))
    long = 0
    for path in paths:
        count = pq.ParquetFile(path).metadata.num_rows
        for i, row in enumerate(parquet(path)):
            image = trimmed(Image.open(io.BytesIO(row["image"]["bytes"])).convert("RGB"))
            # The reader sees 1120 by 48 pixels at most; a longer line would be squeezed.
            if image.width > 24 * image.height:
                long += 1
                continue
            back = path == paths[-1] and i >= count - min(400, count // 4)
            pack.add("val" if back else "train", "line", "german", path.stem, image, row["text"])
    print("german: too long", long, flush=True)


SOURCES = {f.__name__: f for f in (gnhk, scads, aida, cross, german)}


def one(work: Path, name: str) -> None:
    pack = Pack(work, name)
    SOURCES[name](work, pack)
    pack.close()


def main() -> int:
    work, names = Path(sys.argv[1]), sys.argv[2:] or list(SOURCES)
    names = [n for n in names if not (work / "pack" / f"val-{n}.json").exists()]
    jobs = [multiprocessing.Process(target=one, args=(work, name)) for name in names]
    for job in jobs:
        job.start()
    for job in jobs:
        job.join()
    return max((abs(job.exitcode) for job in jobs), default=0)


if __name__ == "__main__":
    raise SystemExit(main())
