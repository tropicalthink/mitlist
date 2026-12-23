"""Drawn training lines: what people write on lists and tills print."""

from __future__ import annotations

import io
import os
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
FONTS = "https://raw.githubusercontent.com/google/fonts/main/"
WHITE = (255, 255, 255)


def words_of() -> dict[str, list[str]]:
    words: dict[str, list[str]] = {}
    for row in (HERE / "words.txt").read_text(encoding="utf-8").splitlines():
        if ":" in row:
            language, rest = row.split(":", 1)
            words[language.strip()] = [w.strip() for w in rest.split(",") if w.strip()]
    return words


def list_line(rng: random.Random, words: list[str]) -> str:
    word = rng.choice(words)
    word = rng.choice([word, word, word.lower(), word.capitalize()])
    amount = rng.choice(["", "", "", f"{rng.randint(1, 12)} ", f"{rng.randint(1, 6)}x ",
                         f"{rng.choice([100, 200, 250, 500, 750])} g ",
                         f"{rng.randint(1, 5)} kg ", "1/2 ", "1 l ", "- "])
    tail = rng.choice(["", "", "", "", f" {rng.randint(2, 9)}x", " ?",
                       f" + {rng.choice(words).lower()}"])
    return amount + word + tail


def receipt_line(rng: random.Random, words: list[str], language: str) -> str:
    comma = "." if language == "en" else ","
    price = f"{rng.randint(0, 24)}{comma}{rng.choice([rng.randint(0, 99), 99, 49, 95]):02d}"
    name = " ".join(rng.sample(words, rng.randint(1, 2))).upper()
    return rng.choice([name, price, f"{name} {price}", f"-{price}",
                       f"{price} {rng.choice('ABC')}", f"{rng.randint(1, 6)} x {price}",
                       f"{rng.randint(0, 2)}{comma}{rng.randint(100, 999)} kg"])


def worn(rng: random.Random, image: Image.Image) -> Image.Image:
    """Paper, pen and phone: tilt, slant, rules, shade, blur, noise, a hard JPEG."""
    image = image.rotate(rng.uniform(-2.5, 2.5), expand=True, fillcolor=WHITE,
                         resample=Image.BICUBIC)
    slant = rng.uniform(-0.25, 0.25)
    image = image.transform(image.size, Image.AFFINE,
                            (1, slant, -slant * image.height / 2, 0, 1, 0),
                            resample=Image.BICUBIC, fillcolor=WHITE)
    paper = tuple(rng.randint(205, 252) for _ in range(3))
    sheet = Image.new("RGB", image.size, paper)
    if rng.random() < 0.4:
        pen, step = ImageDraw.Draw(sheet), rng.randint(18, 40)
        rule = tuple(c - rng.randint(15, 60) for c in paper)
        for y in range(rng.randint(0, step), image.height, step):
            pen.line([(0, y), (image.width, y)], fill=rule)
        if rng.random() < 0.5:
            for x in range(rng.randint(0, step), image.width, step):
                pen.line([(x, 0), (x, image.height)], fill=rule)
    image = ImageChops.multiply(image, sheet)
    shade = Image.linear_gradient("L").rotate(rng.choice([0, 90, 180, 270])).resize(image.size)
    dark = Image.blend(Image.new("L", image.size, 255), shade, rng.uniform(0, 0.4))
    image = ImageChops.multiply(image, dark.convert("RGB"))
    if rng.random() < 0.5:
        image = image.filter(ImageFilter.GaussianBlur(rng.uniform(0.3, 1.3)))
    noise = Image.effect_noise(image.size, rng.uniform(4, 22)).convert("RGB")
    image = Image.blend(image, noise, rng.uniform(0, 0.12))
    out = io.BytesIO()
    image.save(out, "JPEG", quality=rng.randint(35, 90))
    return Image.open(out)


def draw(work: Path, lines, count: int, get) -> None:
    rng = random.Random(7)
    words = words_of()
    fonts: dict[str, list[Path]] = {"hand": [], "till": []}
    for row in (HERE / "fonts.txt").read_text().splitlines():
        if row.strip() and not row.startswith("#"):
            kind, path = row.split()
            url = FONTS + path.replace("[", "%5B").replace("]", "%5D")
            fonts[kind].append(get(url, work / "fonts" / os.path.basename(path)))
    for number in range(count):
        language = rng.choice(sorted(words))
        kind = "hand" if rng.random() < 0.7 else "till"
        text = (list_line(rng, words[language]) if kind == "hand"
                else receipt_line(rng, words[language], language))
        font = ImageFont.truetype(str(rng.choice(fonts[kind])), rng.randint(28, 60))
        # A font without the letter draws a box: such a line would teach nonsense.
        box = bytes(font.getmask(chr(0xFFFF)))
        if any(c != " " and bytes(font.getmask(c)) == box for c in text):
            continue
        left, top, right, bottom = font.getbbox(text)
        pad = rng.randint(2, 14)
        size = (int(right - left) + 2 * pad, int(bottom - top) + 2 * pad)
        image = Image.new("RGB", size, WHITE)
        ink = rng.choice([(20, 20, 30), (25, 45, 140), (60, 60, 60), (150, 30, 40), (90, 90, 95)])
        ImageDraw.Draw(image).text((pad - left, pad - top), text, font=font, fill=ink)
        lines.add("val" if number % 100 == 0 else "train",
                  f"drawn/{number // 1000}/{number}", worn(rng, image), text)
