#!/usr/bin/env python3
"""How well an exported reader reads the lines kept back from training.

    python evaluate.py WORK MODEL.onnx

Exact lines and letters wrong (CER), per source. These are not the bar: the
bar's photos never leave the machine the app is measured on.
"""

from __future__ import annotations

import collections
import json
import sys
from pathlib import Path

import numpy as np
import onnxruntime as ort
from PIL import Image

HERE = Path(__file__).resolve().parent


def distance(a: str, b: str) -> int:
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        last, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            last, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, last + (x != y))
    return row[-1]


def main() -> int:
    work, model = Path(sys.argv[1]), sys.argv[2]
    characters = json.loads((HERE / "characters.json").read_text(encoding="utf-8")) + [" "]
    session = ort.InferenceSession(model, providers=["CPUExecutionProvider"])
    name = session.get_inputs()[0].name
    seen = collections.defaultdict(lambda: [0, 0, 0, 0])
    for row in (work / "data/val.txt").read_text(encoding="utf-8").splitlines():
        path, text = row.split("\t", 1)
        image = Image.open(work / "data" / path).convert("RGB")
        width = max(48, round(image.width * 48 / image.height))
        pixels = np.asarray(image.resize((width, 48), Image.BILINEAR), dtype=np.float32)
        # Blue first, as the published models want it.
        tensor = (pixels[:, :, ::-1].transpose(2, 0, 1) / 255 - 0.5) / 0.5
        best = session.run(None, {name: tensor[None]})[0][0].argmax(-1)
        read = "".join(characters[c - 1] for i, c in enumerate(best)
                       if c and (i == 0 or best[i - 1] != c)).strip()
        score = seen[path.split("/")[1]]
        for i, value in enumerate((1, read == text, distance(read, text), len(text))):
            score[i] += value
    for source, (lines, exact, wrong, letters) in sorted(seen.items()):
        print(f"{Path(model).name} {source}: {lines} lines, exact {exact / lines:.1%}, "
              f"letters wrong {wrong / letters:.1%}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
