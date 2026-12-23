#!/usr/bin/env python3
"""Packs the real handwriting the reader trains on into two large files.

    python -I pack.py WORK

Reads the downloads in WORK/raw (see README.md) and writes
WORK/pack/{train,val}.{bin,json}: pictures one after another, and for each its
place, text, source, writer and whether it is a whole line or one word.

- GNHK, the authors' training split (CC BY 4.0): English, phone photos;
- ScaDS.AI German (CC BY 4.0), without the writers the bar measures;
- AIDA (MIT): letters from Finnish business archives, five languages;
- crossed-out words (Wahlin et al., CC BY 4.0): twelve writers, five pens.
"""

import collections
import csv
import io
import json
import os
import sys
import tarfile
import zipfile
from pathlib import Path

import pyarrow.parquet as pq
from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
HEIGHT = 64


class Pack:
    def __init__(self, work: Path) -> None:
        (work / "pack").mkdir(exist_ok=True)
        self.root = work / "pack"
        self.characters = set(json.loads((HERE / "characters.json").read_text(encoding="utf-8")))
        self.files = {s: (self.root / f"{s}.bin").open("wb") for s in ("train", "val")}
        self.rows: dict[str, list] = {"train": [], "val": []}

    def add(self, split: str, kind: str, source: str, writer: str, image: Image.Image, text: str) -> None:
        text = " ".join(text.split())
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
            (self.root / f"{split}.json").write_text(json.dumps(rows, ensure_ascii=False), encoding="utf-8")
            print(split, collections.Counter((r[3], r[2]) for r in rows))


def boxed(photo: Image.Image, words: list, pad: float) -> Image.Image:
    xs = [w["polygon"][f"x{k}"] for w in words for k in range(4)]
    ys = [w["polygon"][f"y{k}"] for w in words for k in range(4)]
    p = int((max(ys) - min(ys)) * pad)
    return photo.crop((max(0, min(xs) - p), max(0, min(ys) - p),
                       min(photo.width, max(xs) + p), min(photo.height, max(ys) + p)))


def gnhk(work: Path, pack: Pack) -> None:
    train = work / "raw" / "gnhk_train.zip"
    if not train.exists():
        with zipfile.ZipFile(work / "raw" / "gnhk.zip") as z:
            inner = next(n for n in z.namelist() if n.endswith("train_data.zip"))
            with z.open(inner) as source, train.open("wb") as out:
                while chunk := source.read(1 << 20):
                    out.write(chunk)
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
                bad = [w["type"] != "H" or (w["text"].startswith("%") and len(w["text"]) > 2) for w in words]
                words.sort(key=lambda w: w["polygon"]["x0"] + w["polygon"]["x3"])
                if not any(bad):
                    pack.add(split, "line", "gnhk", page, boxed(photo, words, 0.06), " ".join(w["text"] for w in words))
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


def main() -> int:
    work = Path(sys.argv[1])
    pack = Pack(work)
    gnhk(work, pack)
    scads(work, pack)
    for split, limit in (("train", 10**9), ("validation", 400)):
        for i, row in enumerate(parquet(work / "raw" / f"aida-{split}.parquet")):
            if i >= limit:
                break
            pack.add("train" if split == "train" else "val", "line", "aida", row["file_name"].rsplit("_", 1)[0],
                     Image.open(io.BytesIO(row["image"]["bytes"])).convert("RGB"), row["text"])
    for name, split, limit in (("train-0", "train", 10**9), ("train-1", "train", 10**9), ("validation", "val", 1500)):
        for i, row in enumerate(parquet(work / "raw" / f"cross-{name}.parquet")):
            if i >= limit:
                break
            # A scratched-out word is gone: teaching it would teach guessing.
            if row["label"] in ("scratch", "mix"):
                continue
            pack.add(split, "word", "cross", row["writing_tool"],
                     Image.open(io.BytesIO(row["image"]["bytes"])).convert("RGB"), row["text"])
    pack.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
