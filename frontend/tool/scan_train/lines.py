"""Endless training lines: real handwriting, real words set side by side, drawn ones."""

import io
import json
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
WHITE = (255, 255, 255)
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
    def __init__(self, root: Path, split: str) -> None:
        self.path = root / f"{split}.bin"
        self.rows = json.loads((root / f"{split}.json").read_text(encoding="utf-8"))
        self.file = None

    def image(self, row) -> Image.Image:
        if self.file is None:
            self.file = self.path.open("rb")
        self.file.seek(row[0])
        return Image.open(io.BytesIO(self.file.read(row[1]))).convert("RGB")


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
    """The text in a font, bent a little, black on white; None if a letter is missing."""
    path = rng.choice(fonts)
    font = ImageFont.truetype(str(path), rng.randint(34, 58))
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
    return bent(rng, image)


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


def composed(rng, source, by_writer, writers):
    """One to four real words of one hand on one line, each on the common baseline."""
    rows = by_writer[rng.choice(writers)]
    chosen = [rng.choice(rows) for _ in range(rng.choice([1, 1, 2, 2, 3, 4]))]
    if len(chosen) > 1 and rng.random() < 0.3:
        numbers = [r for r in rows if r[5][0].isdigit()]
        if numbers:
            chosen[0] = rng.choice(numbers)
    unit = rng.uniform(14, 20)
    placed, x = [], 6
    top = bottom = 0
    for row in chosen:
        text = row[5]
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
    return sheet, " ".join(r[5] for r in chosen)


def crowded(rng, ink):
    """The rows above and below reach into the picture, as on a page written full."""
    w, h = ink.size
    out = ink
    for way in rng.sample((-1, 1), rng.choice([1, 1, 2])):
        other = ImageChops.offset(ink, rng.randrange(w), 0)
        row = Image.new("L", ink.size, 255)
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

    def __init__(self, work: Path, mix) -> None:
        self.source = Source(work / "pack", "train")
        self.mix = mix
        self.characters = json.loads((HERE / "characters.json").read_text(encoding="utf-8")) + [" "]
        self.index = {c: i + 1 for i, c in enumerate(self.characters)}
        self.lines, self.words, self.phrases = {}, {}, []
        for row in self.source.rows:
            if row[2] == "phrase":
                self.phrases.append(row)
            elif row[2] == "line":
                self.lines.setdefault(row[3], []).append(row)
            elif any(c.isalnum() for c in row[5]):
                self.words.setdefault(row[3], {}).setdefault(row[4], []).append(row)
        self.names = json.loads((work / "names.json").read_text(encoding="utf-8"))
        rng = random.Random(3)
        self.real = {
            "words": sorted({w for row in self.source.rows if row[2] == "line" for w in row[5].split() if len(w) > 2}),
            "pseudo": pseudo_words(self.names, rng, 60000),
        }
        self.hand = sorted((work / "fonts" / "hand").glob("*.ttf"))
        self.till = sorted((work / "fonts" / "till").glob("*.ttf"))

    def one(self, rng):
        kind = rng.choices(list(self.mix), list(self.mix.values()))[0]
        if kind == "real":
            name = rng.choices(["gnhk", "scads", "aida"], [0.6, 0.3, 0.1])[0]
            row = rng.choice(self.lines[name])
            return worn(rng, self.source.image(row), 0.6), row[5], False
        if kind == "phrase":
            row = rng.choice(self.phrases)
            return worn(rng, self.source.image(row), 0.5), row[5], False
        if kind == "words":
            name = rng.choices(["gnhk", "scads", "cross"], [0.45, 0.3, 0.25])[0]
            writers = self.words[name]
            ink, text = composed(rng, self.source, writers, list(writers))
        else:
            text = " ".join((list_text(rng, self.names, self.real) if kind == "hand" else till_text(rng, self.names)).split())
            ink = drawn(rng, text, self.hand if kind == "hand" else self.till)
            if ink is None:
                return None
        if kind != "till" and rng.random() < 0.4:
            ink = crowded(rng, ink)
        if kind != "till" and rng.random() < 0.08:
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
