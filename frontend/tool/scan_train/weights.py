#!/usr/bin/env python3
"""Cut the published training weights to the characters the app reads.

    python weights.py WORK

The published reader knows 18,708 characters; the app decodes 539 of them
(characters.json, the shipped model's own list, in its order). Taking those
rows out of the two heads keeps what they know, where Paddle on its own would
drop a head of another size and start it from noise.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import paddle

HERE = Path(__file__).resolve().parent


def main() -> int:
    work = Path(sys.argv[1])
    kept = json.loads((HERE / "characters.json").read_text(encoding="utf-8"))
    every = (work / "PaddleOCR/ppocr/utils/dict/ppocrv6_dict.txt").read_text(
        encoding="utf-8").split("\n")
    if every and every[-1] == "":
        every.pop()
    at = {c: i for i, c in enumerate(every)}
    rows = [at[c] for c in kept]
    n = len(every)
    # CTC: blank, the characters, space. NRTR: four marks, the characters, space
    # and whatever follows.
    heads = {n + 2: [0, *(1 + i for i in rows), n + 1]}
    for size in range(n + 4, n + 8):
        heads[size] = [0, 1, 2, 3, *(4 + i for i in rows), *range(4 + n, size)]
    weights = paddle.load(str(work / "raw/small_rec.pdparams"))
    cut = []
    for name, tensor in weights.items():
        for axis, size in enumerate(tensor.shape):
            if size in heads:
                weights[name] = paddle.index_select(
                    paddle.to_tensor(tensor), paddle.to_tensor(heads[size]), axis=axis)
                cut.append(f"{name} {list(tensor.shape)} -> {list(weights[name].shape)}")
    if not any("ctc" in line for line in cut):
        raise SystemExit("found no reading head to cut: the published weights changed")
    print("\n".join(cut))
    (work / "weights").mkdir(exist_ok=True)
    paddle.save(weights, str(work / "weights/start.pdparams"))
    (work / "weights/characters.txt").write_text("\n".join(kept) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
