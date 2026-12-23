#!/usr/bin/env python3
"""Optional: receipt lines labelled by a big reader, only if its labels hold up.

    python receipts.py check WORK          # may it label at all?
    python receipts.py label WORK COUNT    # then label COUNT new receipts
    [--second-look URL]                    # flide serve with ocr-decision-0.8b

Off unless train.sh gets --with-receipts, for two reasons a person must settle
first: Open Prices photos are CC BY-SA (share-alike), and people photograph
their own receipts, so a photo can show a name or a card number.

PaddleOCR-VL 1.8 (Apache 2.0) writes every line with its place. Its labels are
never taken on trust:

1. "check" reads the receipts whose answers were written by eye (trusted.json,
   the tune half) and stops the run below 98% of prices or 90% of names right.
2. The main filter for new photos is arithmetic: the priced lines above the
   total must add up to it to the cent. Everything else is dropped.
3. With --second-look, ocr-decision-0.8b also drops a page when it sees invented
   text or a loop. Its limit is set on the trusted receipts, by breaking right
   transcriptions on purpose; it cannot see one or two missing lines, which the
   sum can, and it never learnt receipts. It only ever removes pages.
"""

from __future__ import annotations

import base64
import io
import json
import re
import sys
import time
import urllib.request
from difflib import SequenceMatcher
from pathlib import Path

from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
API = "https://prices.openfoodfacts.org/"
AGENT = {"User-Agent": "research-script/1.0"}
SPOT = re.compile(r"(.+?)((?:<\|LOC_\d+\|>){8})", re.S)
PRICE = re.compile(r"(?<![\d.,])(-?)\s?(\d{1,4})[.,](\d{2})(?!\d)\s*(?:€|EUR)?\s*[A-Z*]{0,2}\s*$")
TOTAL = re.compile(r"\b(total|summe|totaal|gesamt|zu zahlen|te betalen|à payer|a pagar)\b", re.I)
NOT_TOTAL = re.compile(r"sub|zwischen|sous|tax|mwst|btw|iva|tva", re.I)
PRIVATE = re.compile(r"[*xX•]{4,}|\b\d{4} \d{4}\b|card|karte|carte|tarjeta|kaart|auth|kunde|client|"
                     r"cliente|klant|customer|cashier|caissi|kassier|name|tel|@", re.I)


def fetch(url: str) -> bytes:
    time.sleep(1.1)
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120) as r:
        return r.read()


def photo(file: str) -> Image.Image:
    return ImageOps.exif_transpose(Image.open(io.BytesIO(fetch(API + "img/" + file)))).convert("RGB")


class Reader:
    def __init__(self) -> None:
        import torch
        from transformers import AutoModelForImageTextToText, AutoProcessor

        name = "PaddlePaddle/PaddleOCR-VL-1.8"
        self.torch = torch
        self.model = AutoModelForImageTextToText.from_pretrained(
            name, dtype=torch.bfloat16).to("cuda").eval()
        self.processor = AutoProcessor.from_pretrained(name)

    def lines(self, image: Image.Image) -> list[tuple[str, tuple[float, float, float, float]]]:
        """(text, left, top, right, bottom as shares of the photo), top down."""
        size = {"shortest_edge": self.processor.image_processor.size["shortest_edge"],
                "longest_edge": 2048 * 28 * 28}
        inputs = self.processor.apply_chat_template(
            [{"role": "user", "content": [{"type": "image", "image": image},
                                          {"type": "text", "text": "Spotting:"}]}],
            add_generation_prompt=True, tokenize=True, return_dict=True, return_tensors="pt",
            processor_kwargs={"images_kwargs": {"size": size}}).to(self.model.device)
        with self.torch.inference_mode():
            out = self.model.generate(**inputs, max_new_tokens=6000)
        text = self.processor.decode(out[0, inputs["input_ids"].shape[-1]:].tolist())
        found = []
        for words, places in SPOT.findall(text):
            p = [int(n) / 1000 for n in re.findall(r"\d+", places)]
            found.append((words.strip(), (min(p[::2]), min(p[1::2]), max(p[::2]), max(p[1::2]))))
        if text.strip() and not found:
            raise SystemExit("the reader's answer has no places in it: its format changed")
        return sorted(found, key=lambda line: line[1][1])


def rows(lines) -> list[str]:
    """Lines side by side on the paper, joined left to right."""
    out: list[list] = []
    for text, box in lines:
        middle = (box[1] + box[3]) / 2
        if out and out[-1][0] <= middle <= out[-1][1]:
            out[-1][2].append((box[0], text))
        else:
            out.append([box[1], box[3], [(box[0], text)]])
    return [" ".join(t for _, t in sorted(row[2])) for row in out]


def cents(row: str) -> int | None:
    m = PRICE.search(row)
    return None if not m else (-1 if m[1] else 1) * (int(m[2]) * 100 + int(m[3]))


def adds_up(page: list[str]) -> bool:
    for i, row in enumerate(page):
        if TOTAL.search(row) and not NOT_TOTAL.search(row) and (total := cents(row)):
            above = [c for r in page[:i] if not NOT_TOTAL.search(r) and (c := cents(r)) is not None]
            # Something printed above the first line may carry a price as well.
            return any(len(above) - k >= 2 and sum(above[k:]) == total for k in range(3))
    return False


def ask(url: str, image: Image.Image, text: str) -> float:
    """The higher of "invented text" and "loop"."""
    small = image.copy()
    small.thumbnail((1024, 1024))
    out = io.BytesIO()
    small.save(out, "JPEG", quality=90)
    data = "data:image/jpeg;base64," + base64.b64encode(out.getvalue()).decode()
    body = {
        "state": {"page": "<image:1>", "ocr_transcription": text},
        "media": [{"type": "image", "data": data}],
        "questions": {
            "extra": {"type": "noul", "instructions":
                      "Does this transcription contain text that is not printed on the page?"},
            "loop": {"type": "noul", "instructions":
                     "Is this transcription stuck in a loop, repeating a pattern again and "
                     "again instead of reading new text?"}}}
    request = urllib.request.Request(url + "/v1/systemone", data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=60) as r:
        answers = json.loads(r.read())["answers"]
    return max(answers["extra"]["noul"], answers["loop"]["noul"])


def check(work: Path, url: str | None) -> int:
    trusted = json.loads((HERE / "trusted.json").read_text(encoding="utf-8"))["receipts"]
    reader, prices, names, count, pages = Reader(), 0, 0, 0, []
    for receipt in trusted:
        image = photo(receipt["file"])
        page = rows(reader.lines(image))
        pages.append((image, page))
        left = list(page)
        for name, amount, *_ in receipt["lines"]:
            count += 1
            like = [(SequenceMatcher(None, name.lower(), r.lower()[:len(name) + 6]).ratio(), i)
                    for i, r in enumerate(left) if cents(r) == amount]
            if like:
                best, at = max(like)
                prices += 1
                names += best >= 0.8
                left.pop(at)
    print(f"{len(trusted)} trusted receipts, {count} lines: "
          f"prices {prices / count:.1%}, names {names / count:.1%}")
    result = {"ok": prices / count >= 0.98 and names / count >= 0.9, "limit": None}
    if url:
        good = sorted(ask(url, image, "\n".join(page)) for image, page in pages)
        bad = sorted(score for i, (image, page) in enumerate(pages) for score in (
            ask(url, image, "\n".join(page + pages[i - 1][1][:12])),
            ask(url, image, "\n".join(page[:6] + page[3:6] * 12))))
        limit = good[int(len(good) * 0.95)]
        caught = sum(b > limit for b in bad) / len(bad)
        print(f"second look: limit {limit:.3f} keeps 95% of right pages, catches {caught:.0%} of broken")
        # One that misses half of what was broken on purpose is not worth asking.
        result["limit"] = limit if caught >= 0.5 else None
    (work / "receipts.json").write_text(json.dumps(result))
    print("may label" if result["ok"] else "labels are not good enough: no receipts in this run")
    return 0


def label(work: Path, count: int, url: str | None) -> int:
    from data import Lines

    allowed = json.loads((work / "receipts.json").read_text())
    if not allowed["ok"]:
        return 0
    never = set(json.loads((HERE / "trusted.json").read_text(encoding="utf-8"))["measured"])
    reader, lines, kept, seen, number = Reader(), Lines(work), 0, 0, 1
    while seen < count:
        answer = json.loads(fetch(f"{API}api/v1/proofs?type=RECEIPT&size=100&page={number}"))
        number += 1
        if not answer["items"]:
            break
        for item in answer["items"]:
            if item["id"] in never or seen >= count:
                continue
            seen += 1
            try:
                image = photo(item["file_path"])
            except OSError:
                continue
            found = reader.lines(image)
            page = rows(found)
            if not adds_up(page):
                continue
            if url and allowed["limit"] and ask(url, image, "\n".join(page)) > allowed["limit"]:
                continue
            kept += 1
            for i, (text, (l, t, r, b)) in enumerate(found):
                if PRIVATE.search(text) or r - l < 0.02 or b - t < 0.004:
                    continue
                crop = image.crop((int(l * image.width), int(t * image.height),
                                   int(r * image.width), int(b * image.height)))
                crop.thumbnail((4000, 96))
                lines.add("train", f"receipt/{item['id']}-{i}", crop, text)
    with (work / "data/train.txt").open("a", encoding="utf-8") as out:
        out.write("".join(row + "\n" for row in lines.files["train"]))
    print(f"{seen} receipts read, {kept} add up, {len(lines.files['train'])} lines")
    return 0


if __name__ == "__main__":
    second = sys.argv[sys.argv.index("--second-look") + 1] if "--second-look" in sys.argv else None
    folder = Path(sys.argv[2])
    raise SystemExit(check(folder, second) if sys.argv[1] == "check"
                     else label(folder, int(sys.argv[3]), second))
