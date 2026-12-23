"""Endless training lines: real handwriting, real words set side by side, drawn ones."""

import io
import json
import os
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
WHITE = (255, 255, 255)
# How often a real line, or a word to set beside others, comes from where.
LINES = {"gnhk": 0.4, "scads": 0.25, "german": 0.2, "aida": 0.15}
WORDS = {"gnhk": 0.4, "scads": 0.4, "cross": 0.2}
UNITS = ["g", "g", "kg", "kg", "ml", "l", "L", "x", "x", "St", "Stk", "Pck", "Dose", "Dosen", "Bund", "Glas", "Fl",
         "pack", "packs", "bag", "cans", "tin", "bottles", "lb", "oz", "dozen", "pkgs", "paquet", "boîte", "bouteille",
         "paquete", "lata", "botella", "pak", "blik", "zak", "bos", "Tüte", "Becher", "Flasche"]
LOW, UP = set("gjpqyçş,;"), set("bdfhkltißäöüéèêàâôîûñ0123456789%&/()!?'\"")


def pseudo_words(names, rng, count):
    """Words nobody wrote, letter by letter like the names: read, do not guess."""
    after = {}
    for name in names:
        word = f"  {name.lower()} "
        for i in range(2, len(word)):
            after.setdefault(word[i - 2:i], []).append(word[i])
    out = []
    while len(out) < count:
        word = "  "
        while len(word) < 16:
            c = rng.choice(after[word[-2:]])
            if c == " ":
                break
            word += c
        if len(word) > 4:
            out.append(word[2:].capitalize() if rng.random() < 0.5 else word[2:])
    return out


class Source:
    """The packed pictures of one split, by source, kind and writer.

    Two million Python objects copied into every worker would eat the memory, so
    all but the grouping lives in arrays. Parts that hands.py finishes later are
    taken in by look().
    """

    def __init__(self, root: Path, split: str) -> None:
        self.root, self.split, self.taken = root, split, set()
        self.parts, self.groups = [], {}
        self.look()

    def look(self) -> None:
        for path in sorted(self.root.glob(f"{self.split}*.json")):
            if path.name in self.taken:
                continue
            self.taken.add(path.name)
            rows = json.loads(path.read_text(encoding="utf-8"))
            texts = [row[5].encode() for row in rows]
            part = len(self.parts)
            self.parts.append((path.with_suffix(".bin"), np.array([row[0] for row in rows], np.int64),
                               np.array([row[1] for row in rows], np.int32),
                               np.array([row[6] if len(row) > 6 else 0 for row in rows], np.int16),
                               np.cumsum([0, *map(len, texts)]), b"".join(texts)))
            found = {}
            for i, row in enumerate(rows):
                found.setdefault((row[3], row[2]), {}).setdefault(row[4], []).append(i)
            for key, writers in found.items():
                group = self.groups.setdefault(key, [])
                for writer, own in writers.items():
                    group.append((part, np.array(own, np.int32)))

    def pick(self, rng, *key):
        """A row of any writer, each as likely as the others."""
        part, own = rng.choice(self.groups[key])
        return part, int(own[rng.randrange(len(own))])

    def text(self, row) -> str:
        part, i = row
        ends, blob = self.parts[part][4:]
        return blob[ends[i]:ends[i + 1]].decode()

    def height(self, row) -> int:
        """How high the picture was before it was packed, where that is known."""
        return int(self.parts[row[0]][3][row[1]])

    def image(self, row) -> Image.Image:
        path, at, size = self.parts[row[0]][:3]
        # Opened late, so that every worker has a file of its own.
        file = FILES.get((os.getpid(), path)) or FILES.setdefault((os.getpid(), path), path.open("rb"))
        return Image.open(io.BytesIO(os.pread(file.fileno(), int(size[row[1]]), int(at[row[1]])))).convert("RGB")


FILES = {}


def list_text(rng, names, real):
    r = rng.random()
    if r < 0.55:
        # Everyday names come first in the file and most often on lists.
        word = names[min(int(rng.expovariate(1 / 1500)), len(names) - 1)] if rng.random() < 0.6 else rng.choice(names)
    elif r < 0.8:
        word = rng.choice(real["pseudo"])
    else:
        word = " ".join(rng.sample(real["words"], rng.randint(1, 2)))
    word = rng.choice([word, word, word.lower(), word.capitalize(), word.upper() if rng.random() < 0.4 else word])
    n = rng.choice([1, 1, 2, 2, 2, 3, 3, 4, 5, 6, 8, 10, 12])
    big = rng.choice([50, 100, 150, 200, 250, 300, 400, 500, 750])
    amount = rng.choice(["", "", "", "", f"{n} ", f"{n} ", f"{n}x ", f"{n} x ", f"{big}g ", f"{big} g ", f"{n}kg ",
                         f"{n} kg ", f"{n},5 kg ", f"{n}.5 l ", "1/2 ", "½ ", f"{n}l ", f"{n} {rng.choice(UNITS)} ",
                         f"{n} {rng.choice(UNITS)} ", f"{n}-{n + 1} "])
    head = rng.choice(["", "", "", "", "- ", "-", "• ", "* ", f"{rng.randint(1, 20)}. "])
    tail = rng.choice(["", "", "", "", "", "", f" {n}x", f" x{n}", f" x {n}", f" ({n})", f" {n}", f" {big}g", " ?", "?",
                       " !!", f" + {rng.choice(names).lower()}", f", {rng.choice(names)}", f" / {rng.choice(names)}",
                       f" {n},{rng.randint(10, 99)}", f" {n}.{rng.randint(10, 99)} €"])
    return head + amount + word + tail


def amount_text(rng):
    """What stands before or after a name, or alone where the detector cut it off."""
    n, big = rng.choice([1, 2, 2, 3, 4, 5, 6, 8, 10, 12, 20]), rng.choice([50, 100, 125, 150, 200, 250, 300, 400, 500, 500, 750])
    return rng.choice([f"{n}x", f"{n}x", f"{n} x", f"x{n}", f"{n}", f"{big}g", f"{big} g", f"{big} ml", f"{n} kg", f"{n}kg",
                       f"{n} l", f"{n}L", "1/2", "1/4", "3/4", f"{n} 1/2", "1/2 l", "1/2 kg", "½", f"{n},5 kg", f"{n}.5 l",
                       f"{n} {rng.choice(UNITS)}", f"{n} {rng.choice(UNITS)}", f"({n})", f"{n}-{n + 1}"])


def till_text(rng, names):
    comma = rng.choice([",", "."])
    price = f"{rng.randint(0, 24)}{comma}{rng.choice([rng.randint(0, 99), 99, 49, 95]):02d}"
    name = " ".join(rng.sample(names, rng.randint(1, 2)))
    name = rng.choice([name.upper(), name.upper(), name])
    day = f"{rng.randint(1, 28):02d}{rng.choice('./-')}{rng.randint(1, 12):02d}.{rng.randint(2015, 2027)}"
    times = rng.choice(["x", "X", "×", "*", "@"])
    digits = "".join(rng.choice("0123456789") for _ in range(rng.randint(4, 13)))
    code = "".join(rng.choice("ABCDEFGHIKLMNOPRSTUVWXYZ0123456789") for _ in range(rng.randint(3, 9)))
    size = f"{rng.choice([5, 75, 100, 125, 250, 500, 750])}{rng.choice(['G', 'g', 'ML', 'ml', 'CL', ' G', 'KG', 'kg'])}"
    short = " ".join(w[:rng.randint(2, 6)] for w in name.split()) + rng.choice(["", ".", " " + size])
    return rng.choice([name, name, price, f"{name} {price}", f"-{price}", f"{price} {rng.choice('ABC')}",
                       digits, f"{code} {digits}", short, short, f"{short} {price}", f"{name} {size}",
                       f"{price} €", f"€ {price}", f"{price} EUR", f"£{price}", f"{price}-", f"{digits[:4]} {digits[4:]}",
                       f"{rng.randint(1, 6)} {times} {price}", f"{rng.randint(0, 2)}{comma}{rng.randint(100, 999)} kg x {price} €/kg", f"{rng.randint(0, 2)}{comma}{rng.randint(100, 999)} kg",
                       f"{rng.choice(['TOTAL', 'SUMME', 'Total', 'Summe', 'TOTAAL', 'A PAYER'])} {rng.choice(['', 'EUR '])}{price}",
                       day, f"{day} {rng.randint(7, 21):02d}:{rng.randint(0, 59):02d}"])


def drawn(rng, text, fonts):
    """The text in a font, bent a little, black on white, and what it says; None if a letter is
    missing. Some fonts have capitals only."""
    path = rng.choice(fonts)
    font = ImageFont.truetype(str(path), rng.randint(34, 58))
    if bytes(font.getmask("a")) == bytes(font.getmask("A")) and bytes(font.getmask("r")) == bytes(font.getmask("R")):
        text = "".join(c.upper() if len(c.upper()) == 1 else c for c in text)
    box = bytes(font.getmask(chr(0xFFFF)))
    if any(c != " " and bytes(font.getmask(c)) == box for c in set(text)):
        return None
    left, top, right, bottom = font.getbbox(text)
    if right - left < 6 or bottom - top < 6 or right - left > 2600:
        return None
    pad = 8
    image = Image.new("L", (int(right - left) + 2 * pad, int(bottom - top) + 2 * pad), 255)
    ImageDraw.Draw(image).text((pad - left, pad - top), text, font=font, fill=0)
    if rng.random() < 0.35:
        image = image.filter(ImageFilter.MinFilter(3) if rng.random() < 0.6 else ImageFilter.MaxFilter(3))
    return bent(rng, image), text


def bent(rng, image):
    """The baseline drifts and letters widen and narrow, as a hand does."""
    a = np.asarray(image)
    h, w = a.shape[:2]
    x = np.arange(w)
    def wave(size, low, high):
        length = rng.uniform(low, high) * h
        return size * np.sin(2 * np.pi * (x / length + rng.random()))
    across = np.clip(x + wave(rng.uniform(0, 0.10) * h, 1.5, 5), 0, w - 1).astype(np.int32)
    down = (wave(rng.uniform(0, 0.05) * h, 1, 3) + wave(rng.uniform(0, 0.08) * h, 4, 12)).astype(np.int32)
    rows = np.clip(np.arange(h)[:, None] + down[None, :], 0, h - 1)
    return Image.fromarray(a[rows, across[None, :]])


def ink_of(rng, image, row_text, unit):
    """A word cut free: what the pen does to white paper, high as [unit] asks; above and below
    the line it stands on, and the paper it was on."""
    up = 1.75 if any(c in UP or c.isupper() for c in row_text) else 1.05
    low = 0.7 if any(c in LOW for c in row_text) else 0.05
    height = max(8, round((up + low) * unit))
    image = image.resize((max(4, round(image.width * height / image.height)), height), Image.BILINEAR)
    a = np.asarray(image, dtype=np.float32)
    paper = np.percentile(a.reshape(-1, 3), 85, axis=0) + 1e-3
    if paper.mean() < 90:
        return None
    ink = np.clip(a / paper * rng.uniform(1.0, 1.08), 0, 1)
    # The air a crop has at its sides would make every gap wide.
    seen = np.flatnonzero(ink.mean(-1).min(0) < 0.75)
    if len(seen):
        ink = ink[:, max(0, seen[0] - 1):seen[-1] + 2]
    return ink, round(up * unit), paper


def joined(rng, source):
    """One to three words of one hand side by side, on the paper of the first: what a list line
    looks like when its words come from anywhere."""
    part, own = rng.choice(source.groups["hands", "word"])
    count = rng.choices([1, 2, 3], [0.3, 0.42, 0.28])[0]
    rows = [(part, int(own[rng.randrange(len(own))])) for _ in range(count)]
    if rng.random() < 0.3:
        # hands.py packs up to a quarter of numbers and capitals; let one lead now and then.
        for _ in range(12):
            other = (part, int(own[rng.randrange(len(own))]))
            text = source.text(other)
            if text[:1].isdigit() or 2 <= len(text) <= 6 and text.isupper():
                rows[0] = other
                break
    texts = [source.text(row) for row in rows]
    if count == 1 and rng.random() < 0.6:
        return source.image(rows[0]), texts[0], True
    base, gap = rng.uniform(13, 20), rng.uniform(0.35, 1.5)
    # The words keep the sizes this hand gave them, within reason.
    sizes = []
    for row, text in zip(rows, texts):
        tall = 1.75 if any(c in UP or c.isupper() for c in text) else 1.05
        sizes.append(source.height(row) / (tall + (0.7 if any(c in LOW for c in text) else 0.05)))
    middle = sorted(sizes)[len(sizes) // 2] or 1
    words = [ink_of(rng, source.image(row), text, base * min(1.35, max(0.75, size / middle)))
             for row, text, size in zip(rows, texts, sizes)]
    if any(word is None for word in words):
        return None
    top = max(up for _, up, _ in words) + round(0.3 * base)
    below = max(ink.shape[0] - up for ink, up, _ in words) + round(0.3 * base)
    gaps = [round(gap * base * rng.uniform(0.7, 1.4)) for _ in words]
    edge = rng.randint(2, 9)
    sheet = np.ones((top + below, 2 * edge + sum(ink.shape[1] for ink, *_ in words) + sum(gaps[1:]), 3), dtype=np.float32)
    x, line = edge, 0.0
    for i, (ink, up, _) in enumerate(words):
        x += gaps[i] if i else 0
        y = min(max(0, top - up + round(line)), sheet.shape[0] - ink.shape[0])
        sheet[y:y + ink.shape[0], x:x + ink.shape[1]] *= ink
        x += ink.shape[1]
        line += rng.gauss(0, 0.08) * base
    ink = Image.fromarray((sheet * 255).astype(np.uint8))
    if rng.random() < 0.3:
        ink = crowded(rng, ink)
    paper = words[0][2] if rng.random() < 0.7 else np.array([rng.randint(190, 252) for _ in range(3)], dtype=np.float32)
    done = np.asarray(ink, dtype=np.float32) / 255 * paper
    if rng.random() < 0.3:
        step = rng.randint(14, 40)
        done[rng.randint(0, step)::step] *= rng.uniform(0.75, 0.95)
    return Image.fromarray(np.clip(done, 0, 255).astype(np.uint8)), " ".join(texts), False


def composed(rng, source, writers):
    """One to four real words of one hand on one line, each on the common baseline."""
    part, own = rng.choice(writers)
    chosen = [(part, int(own[rng.randrange(len(own))])) for _ in range(rng.choice([1, 1, 2, 2, 3, 4]))]
    unit = rng.uniform(14, 20)
    placed, x = [], 6
    top = bottom = 0
    for row in chosen:
        text = source.text(row)
        up = 1.75 if any(c in UP or c.isupper() for c in text) else 1.05
        low = 0.7 if any(c in LOW for c in text) else 0.05
        image = ImageOps.grayscale(source.image(row))
        height = max(8, round((up + low) * unit * rng.uniform(0.92, 1.08)))
        width = max(4, round(image.width * height / image.height))
        a = np.asarray(image.resize((width, height), Image.BILINEAR), dtype=np.float32)
        paper = np.percentile(a, 85) + 1e-3
        ink = np.clip(a / paper * 1.06, 0, 1) * 255
        placed.append((x, round(-up * unit), Image.fromarray(ink.astype(np.uint8))))
        top, bottom = min(top, round(-up * unit)), max(bottom, round(-up * unit) + height)
        x += width + round(rng.uniform(0.5, 1.6) * unit)
    pad = rng.randint(2, 8)
    sheet = Image.new("L", (x + 2, bottom - top + 2 * pad), 255)
    for left, y, image in placed:
        sheet.paste(image, (left, y - top + pad))
    return sheet, " ".join(source.text(row) for row in chosen)


def crowded(rng, ink):
    """The rows above and below reach into the picture, as on a page written full."""
    w, h = ink.size
    out = ink
    for way in rng.sample((-1, 1), rng.choice([1, 1, 2])):
        other = ImageChops.offset(ink, rng.randrange(w), 0)
        row = Image.new(ink.mode, ink.size, 255 if ink.mode == "L" else WHITE)
        row.paste(other, (0, round(way * h * rng.uniform(0.68, 0.92))))
        out = ImageChops.darker(out, row)
    return out


def struck(rng, image):
    pen = ImageDraw.Draw(image)
    y = image.height * rng.uniform(0.4, 0.65)
    for _ in range(rng.choice([1, 1, 2])):
        pen.line([(rng.uniform(0, 12), y + rng.uniform(-4, 4)), (image.width - rng.uniform(0, 12), y + rng.uniform(-6, 6))],
                 fill=rng.randint(0, 60), width=rng.choice([1, 2, 2, 3]))
    return image


def on_paper(rng, ink):
    """Ink of some colour on some paper, ruled or not."""
    pen = rng.choice([(20, 20, 30), (25, 45, 140), (25, 45, 140), (60, 60, 60), (150, 30, 40), (90, 90, 95), (30, 90, 60)])
    a = np.asarray(ink, dtype=np.float32)[..., None] / 255
    paper = np.array([rng.randint(195, 252) for _ in range(3)], dtype=np.float32)
    if rng.random() < 0.15:
        paper = np.array([rng.randint(200, 250), rng.randint(180, 230), rng.randint(90, 170)], dtype=np.float32)
    sheet = np.broadcast_to(paper, (*a.shape[:2], 3)).copy()
    if rng.random() < 0.4:
        step, rule = rng.randint(14, 40), rng.uniform(0.7, 0.93)
        sheet[rng.randint(0, step)::step] *= rule
        if rng.random() < 0.5:
            sheet[:, rng.randint(0, step)::step] *= rule
    return Image.fromarray(np.clip(sheet * a + np.array(pen, dtype=np.float32) * (1 - a), 0, 255).astype(np.uint8))


def worn(rng, image, hard=1.0):
    """What a phone does to it: tilt, slant, cut, shade, blur, noise, a hard JPEG."""
    fill = tuple(int(v) for v in np.percentile(np.asarray(image).reshape(-1, 3), 80, axis=0))
    if rng.random() < 0.7:
        slant = rng.gauss(0, 0.12 * hard)
        tilt = rng.gauss(0, 0.018 * hard)
        image = image.transform(image.size, Image.AFFINE,
                                (1, slant, -slant * image.height / 2, tilt, 1, -tilt * image.width / 2),
                                resample=Image.BILINEAR, fillcolor=fill)
    if rng.random() < 0.6:
        w, h = image.size
        cut = [rng.uniform(-0.08, 0.10) * h for _ in range(4)]
        image = image.transform((max(8, int(w + cut[0] + cut[2])), max(8, int(h + cut[1] + cut[3]))), Image.AFFINE,
                                (1, 0, -cut[0], 0, 1, -cut[1]), resample=Image.NEAREST, fillcolor=fill)
    a = np.asarray(image, dtype=np.float32)
    h, w = a.shape[:2]
    if rng.random() < 0.5:
        shade = np.linspace(rng.uniform(0.55, 1), rng.uniform(0.55, 1), w, dtype=np.float32)[None, :, None]
        a = a * shade
    if rng.random() < 0.5:
        low, high = rng.uniform(0, 60), rng.uniform(170, 255)
        a = low + a * (high - low) / 255
    if rng.random() < 0.3:
        a = a + np.random.default_rng(rng.getrandbits(32)).normal(0, rng.uniform(2, 14), (h, w, 1)).astype(np.float32)
    if rng.random() < 0.05:
        a = 255 - a
    image = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    if rng.random() < 0.3:
        image = image.filter(ImageFilter.GaussianBlur(rng.uniform(0.3, 1.2)))
    if rng.random() < 0.3:
        small = rng.uniform(16, 34) / image.height
        if small < 1:
            image = image.resize((max(4, int(image.width * small)), max(8, int(image.height * small))), Image.BILINEAR)
    if rng.random() < 0.4:
        out = io.BytesIO()
        image.save(out, "JPEG", quality=rng.randint(25, 85))
        image = Image.open(out)
    return image


class Lines:
    """Everything a worker needs to make lines; [mix] says of which kind."""

    def __init__(self, work: Path, mix, split="train") -> None:
        self.source = Source(work / "pack", split)
        self.mix = mix
        self.characters = json.loads((HERE / "characters.json").read_text(encoding="utf-8")) + [" "]
        self.index = {c: i + 1 for i, c in enumerate(self.characters)}
        self.names = json.loads((work / "names.json").read_text(encoding="utf-8"))
        rng = random.Random(3)
        words = set()
        for (_, kind), group in self.source.groups.items():
            if kind == "line":
                for part, own in group:
                    words.update(w for i in own for w in self.source.text((part, i)).split() if len(w) > 2)
        self.real = {"words": sorted(words) or self.names, "pseudo": pseudo_words(self.names, rng, 60000)}
        self.hand = sorted((work / "fonts" / "hand").glob("*.ttf"))
        self.till = sorted((work / "fonts" / "till").glob("*.ttf"))
        self.weigh()

    def weigh(self):
        """What there is of the mix; what is missing leaves its share to the rest."""
        have = self.source.groups
        self.from_lines = {k: v for k, v in LINES.items() if (k, "line") in have}
        self.from_words = {k: v for k, v in WORDS.items() if (k, "word") in have}
        ready = {"joined": ("hands", "word") in have, "phrase": ("gnhk", "phrase") in have,
                 "real": bool(self.from_lines), "words": bool(self.from_words)}
        self.now = {k: v for k, v in self.mix.items() if ready.get(k, True)}

    def look(self):
        self.source.look()
        self.weigh()

    def one(self, rng):
        kind = rng.choices(list(self.now), list(self.now.values()))[0]
        source = self.source
        if kind == "real":
            row = source.pick(rng, rng.choices(list(self.from_lines), list(self.from_lines.values()))[0], "line")
            return worn(rng, source.image(row), 0.6), source.text(row), False
        if kind == "phrase":
            row = source.pick(rng, "gnhk", "phrase")
            return worn(rng, source.image(row), 0.5), source.text(row), False
        if kind == "joined":
            made = joined(rng, source)
            return made and (worn(rng, made[0], 0.5 if made[2] else 0.8), made[1], False)
        if kind == "words":
            name = rng.choices(list(self.from_words), list(self.from_words.values()))[0]
            ink, text = composed(rng, source, source.groups[name, "word"])
        else:
            text = " ".join((till_text(rng, self.names) if kind == "till" else amount_text(rng) if kind == "amount"
                             else list_text(rng, self.names, self.real)).split())
            made = drawn(rng, text, self.till if kind == "till" else self.hand)
            if made is None:
                return None
            ink, text = made
        if kind != "till" and rng.random() < 0.4:
            ink = crowded(rng, ink)
        if kind in ("words", "hand") and rng.random() < 0.08:
            ink = struck(rng, ink)
        return worn(rng, on_paper(rng, ink)), text, kind == "till"

    def ready(self, rng):
        while True:
            made = self.one(rng)
            if made is None:
                continue
            image, text, printed = made
            target = [self.index.get(c, 0) for c in text]
            if not target or 0 in target:
                continue
            width = shape(image.width, image.height)
            repeats = sum(a == b for a, b in zip(target, target[1:]))
            if width // 8 < len(target) + repeats + 1:
                continue
            return pixels(image, width), target, printed


def shape(width, height):
    return min(1120, max(48, round(width * 48 / height / 16) * 16))


def pixels(image, width):
    """48 high, blue first, as the published reader wants it."""
    return np.asarray(image.convert("RGB").resize((width, 48), Image.BILINEAR), dtype=np.uint8)[:, :, ::-1].copy()


def batched(items, area):
    """Lines of about one width together, so little of the card works on padding."""
    items.sort(key=lambda r: r[0].shape[1])
    out, now = [], []
    for item in items:
        if now and item[0].shape[1] * (len(now) + 1) > area:
            out.append(now)
            now = []
        now.append(item)
    out.append(now)
    return [together(b) for b in out if b]


def together(items):
    width = max(i[0].shape[1] for i in items)
    x = np.zeros((len(items), 48, width, 3), dtype=np.uint8)
    for k, (image, *_) in enumerate(items):
        x[k, :, :image.shape[1]] = image
        # Paper goes on to the right, rather than a black wall.
        x[k, :, image.shape[1]:] = np.median(image[:, -4:].reshape(-1, 3), axis=0)
    return x, [i[0].shape[1] for i in items], [i[1] for i in items], [len(i) > 2 and i[2] for i in items]
