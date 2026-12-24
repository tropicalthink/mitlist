#!/usr/bin/env python3
"""Packs the words of SSL-HWD (Shree10/SSL-HWD-Words, Apache 2.0): 835 writers.

    python hands.py WORK [--each 1500] [--kept-back 40] [--jobs 8] [--zip FILE]

Reads the 14.5 GB zip in place, by offset, one open file per process: two
million pictures never touch the disk. Writers come in random order and go into
WORK/pack/train-hands-NNN.{bin,json}, some forty to a part; a training running
beside it picks up each part as it is finished. val-hands holds words of whole
writers kept back, and is written first.

Of every writer the same number of words at most, and of one word three at
most, so neither a busy writer nor "the" fills the pack. Left out: letters the
reader does not have, formulas and lone letters, pictures too wide or too
narrow for their label, and (on a card) words of which the published reader is
sure that they say something else.
"""

import argparse
import collections
import csv
import io
import json
import multiprocessing
import os
import random
import re
import struct
import sys
import time
import zlib
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
HEIGHT, PART = 64, 40
LOW, TALL = set("gjpqyçş,;"), set("bdfhkltißäöüéèêàâôîûñ0123456789%&/()!?'\"")
# What stands on a list, besides words: 2, 500, 1/2, 1.5, 2x, 500g, 3rd.
NUMBER = re.compile(r"\d{1,4}([.,/-]\d{1,3})?(x|X|g|kg|ml|l|L|cl|st|nd|rd|th)?")
WORD = re.compile(r"[^\W\d_]+(['’.-][^\W\d_]+)*[.,:;!?]?")
LONE = set("aAIxXgl")


def fits(text: str, letters: set) -> bool:
    if not text or len(text) > 24 or any(c not in letters for c in text):
        return False
    if len(text) == 1:
        return text.isdigit() or text in LONE
    return bool(NUMBER.fullmatch(text) or WORD.fullmatch(text))


def rare(text: str) -> bool:
    """Numbers and short words in capitals: rare in notes, common on lists."""
    return text[:1].isdigit() or 2 <= len(text) <= 6 and text.isupper()


def per_letter(width: int, height: int, text: str) -> float:
    """How wide a letter is, in heights of an x."""
    tall = 1.75 if any(c in TALL or c.isupper() for c in text) else 1.05
    low = 0.7 if any(c in LOW for c in text) else 0.05
    return width / (height / (tall + low)) / len(text)


def directory(path: Path) -> dict:
    """Where every file of the zip is, by writer. (zipfile would need gigabytes for this many.)"""
    size = path.stat().st_size
    with path.open("rb") as file:
        file.seek(max(0, size - 70000))
        tail = file.read()
        end = tail.rfind(b"PK\x05\x06")
        count, length, start = struct.unpack_from("<HLL", tail, end + 10)
        big = tail.rfind(b"PK\x06\x06")
        if big >= 0:
            count, length, start = struct.unpack_from("<QQQ", tail, big + 32)
        file.seek(start)
        book = file.read(length)
    head = struct.Struct("<4s6H3L5H2L")
    writers, at = collections.defaultdict(dict), 0
    for _ in range(count):
        row = head.unpack_from(book, at)
        how, packed, whole, named, more, said, place = row[4], row[8], row[9], row[10], row[11], row[12], row[16]
        name = book[at + 46:at + 46 + named].decode("utf-8", "replace").split("/")
        extra, q = book[at + 46 + named:at + 46 + named + more], 0
        while place == 0xFFFFFFFF and q + 4 <= len(extra):
            kind, long = struct.unpack_from("<HH", extra, q)
            if kind == 1:
                skip = 8 * ((whole == 0xFFFFFFFF) + (packed == 0xFFFFFFFF))
                place = struct.unpack_from("<Q", extra, q + 4 + skip)[0]
            q += 4 + long
        if len(name) == 3 and name[2]:
            writers[name[1]][name[2]] = (place, packed, how)
        at += 46 + named + more + said
    return writers


FILE = None


def opened(path):
    global FILE
    FILE = os.open(path, os.O_RDONLY)


def content(place: int, packed: int, how: int) -> bytes:
    head = os.pread(FILE, 700 + packed, place)
    named, more = struct.unpack_from("<HH", head, 26)
    start = 30 + named + more
    data = head[start:start + packed]
    if len(data) < packed:
        data += os.pread(FILE, packed - len(data), place + start + len(data))
    return zlib.decompress(data, -15) if how == 8 else data


def one_writer(job):
    writer, files, each, seed = job
    letters = set(json.loads((HERE / "characters.json").read_text(encoding="utf-8")))
    rng, why, kept = random.Random(seed), collections.Counter(), []
    labels = {}
    for name in files:
        if name.endswith(".csv"):
            text = content(*files[name]).decode("utf-8-sig", "replace")
            for row in csv.DictReader(io.StringIO(text)):
                labels[row.get("image_filename")] = " ".join((row.get("transcription") or "").split())
    names = [n for n in files if n in labels]
    why["no label"] += sum(n.endswith(".png") for n in files) - len(names)
    rng.shuffle(names)
    names.sort(key=lambda n: not rare(labels[n]))
    few, often, chosen = 0, collections.Counter(), []
    for name in names:
        text = labels[name]
        if not fits(text, letters):
            why["letters or formula"] += 1
        elif often[text] >= 3 or rare(text) and few >= each // 4 or len(chosen) >= each:
            why["enough"] += 1
        else:
            often[text] += 1
            few += rare(text)
            chosen.append(name)
    for name in sorted(chosen, key=lambda n: files[n][0]):
        try:
            image = Image.open(io.BytesIO(content(*files[name])))
            width, height = image.size
            if height < 12 or width < 5 or width * height > 4_000_000:
                why["size"] += 1
                continue
            if not 0.45 <= per_letter(width, height, labels[name]) <= (5 if len(labels[name]) < 3 else 3.2):
                why["width"] += 1
                continue
            image = image.convert("RGB")
        except (OSError, ValueError, zlib.error, struct.error, Image.DecompressionBombError):
            why["broken"] += 1
            continue
        if height > HEIGHT:
            image = image.resize((max(5, round(width * HEIGHT / height)), HEIGHT), Image.LANCZOS)
        out = io.BytesIO()
        image.save(out, "JPEG", quality=90)
        kept.append((out.getvalue(), labels[name], height))
    return writer, kept, why


class Doubt:
    """The published reader as a second pair of eyes."""

    def __init__(self, work: Path) -> None:
        import torch

        import lines as L
        import train as T

        self.torch, self.L, self.T = torch, L, T
        self.model = T.Reader(work).cuda().eval()
        self.letters = json.loads((HERE / "characters.json").read_text(encoding="utf-8")) + [" "]

    def __call__(self, words: list) -> list[bool]:
        """Per (jpeg, text): is it sure that this says something quite different?"""
        items = []
        for i, (data, _) in enumerate(words):
            image = Image.open(io.BytesIO(data))
            items.append((self.L.pixels(image, self.L.shape(*image.size)), i))
        out = [False] * len(words)
        with self.torch.inference_mode():
            for x, widths, which, _ in self.L.batched(items, 60000):
                sure, best = self.model(self.T.to_input(x, "cuda")).float().softmax(-1).max(-1)
                sure, best = sure.cpu().numpy(), best.cpu().numpy()
                for k, i in enumerate(which):
                    n = min(best.shape[1], -(-widths[k] // 8))
                    at = [j for j in range(n) if best[k, j] and (j == 0 or best[k, j] != best[k, j - 1])]
                    read, text = "".join(self.letters[best[k, j] - 1] for j in at), words[i][1]
                    if len(at) > 2 and len(text) > 1 and sure[k, at].mean() > 0.9:
                        out[i] = self.T.distance(read.lower(), text.lower()) > 0.6 * max(len(read), len(text))
        return out


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("work", type=Path)
    p.add_argument("--zip", type=Path)
    p.add_argument("--each", type=int, default=1500, help="words of one writer at most")
    p.add_argument("--kept-back", type=int, default=40, help="writers never trained on")
    p.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) - 1))
    p.add_argument("--unchecked", action="store_true", help="no second pair of eyes")
    a = p.parse_args()
    path, began = a.zip or a.work / "raw" / "hands.zip", time.time()
    root = a.work / "pack"
    if (root / "hands.done").exists():
        return 0
    writers = directory(path)
    print(f"{len(writers)} writers, {sum(map(len, writers.values())):,} files, {time.time() - began:.0f} s", flush=True)
    order = sorted(writers)
    random.Random(1).shuffle(order)
    many = [n for n in order if len(writers[n]) > 60]
    back = many[:min(a.kept_back, len(many) // 5)]
    order = back + [n for n in order if n not in set(back)]
    root.mkdir(parents=True, exist_ok=True)
    jobs = [(n, writers[n], 100 if i < len(back) else a.each, i) for i, n in enumerate(order)]
    del writers
    why, total, number, held, count = collections.Counter(), 0, 0, [], 0
    with multiprocessing.get_context("fork").Pool(a.jobs, opened, (path,)) as pool:
        # Only after the others were started: they must not inherit the card.
        doubt = None if a.unchecked else Doubt(a.work)
        for i, (writer, kept, reasons) in enumerate(pool.imap(one_writer, jobs), 1):
            why += reasons
            held += [(writer, *k) for k in kept]
            count += 1
            if not (i == len(back) or i == len(jobs) or i > len(back) and count >= PART):
                continue
            split = "val-hands" if i <= len(back) else f"train-hands-{number:03d}"
            number += i > len(back)
            wrong = doubt([(d, t) for _, d, t, _ in held]) if doubt else [False] * len(held)
            why["the reader is sure it says something else"] += sum(wrong)
            rows = []
            with (root / f"{split}.bin").open("wb") as out:
                for (who, data, text, height), bad in zip(held, wrong):
                    if not bad:
                        rows.append([out.tell(), len(data), "word", "hands", who, text, height])
                        out.write(data)
            (root / "part").write_text(json.dumps(rows, ensure_ascii=False), encoding="utf-8")
            (root / "part").rename(root / f"{split}.json")
            total += len(rows)
            print(f"{split}: {count} writers, {len(rows):,} words; {total:,} after {time.time() - began:.0f} s", flush=True)
            held, count = [], 0
    print("left out:", dict(why), flush=True)
    if total < 100:
        raise SystemExit("hardly anything kept: has the zip changed?")
    (root / "hands.done").touch()
    return 0


if __name__ == "__main__":
    sys.exit(main())
