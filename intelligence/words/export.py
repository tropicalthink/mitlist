"""Writes what the app ships: python export.py MODEL.npz TAUGHT.tsv ASSET_DIR"""
import json, re, struct, sys
from collections import Counter

import numpy as np

import things
from things import CATEGORIES, LANGS

model, taught, out = sys.argv[1:]
m = np.load(model)
T = m["table"]
# Four bits a number, each row in steps of its own: as good as eight on the bar.
step = np.abs(T).max(1) / 7
scale = float(step.max())
steps = np.maximum(np.ceil(step / scale * 255), 1).astype(np.uint8)
Q = np.clip(np.round(T / (steps[:, None] / 255 * scale)), -7, 7).astype(np.int64) + 8
heads = {k: m[k] for k in m.files if k not in ("table", "pics")}
head = json.dumps(dict(buckets=T.shape[0], dim=T.shape[1], scale=scale, categories=CATEGORIES,
                       pictures=[str(p) for p in m["pics"]], heads={k: [int(v.size), float(np.abs(v).max() / 32767)] for k, v in heads.items()}),
                  ensure_ascii=False, separators=(",", ":")).encode()
head += b" " * (-len(head) % 4)
with open(f"{out}/model.bin", "wb") as f:
    f.write(struct.pack("<I", len(head)) + head)
    for v in heads.values():
        f.write(np.round(v / (np.abs(v).max() / 32767)).astype("<i2").tobytes())
    f.write(steps.tobytes())
    f.write((Q[:, 0::2] | Q[:, 1::2] << 4).astype(np.uint8).tobytes())

pic = {}
for line in open(taught, encoding="utf-8"):
    t, e, c = line.rstrip("\n").split("\t")
    pic[t] = e
own = {}
try:
    for line in open(f"{things.HERE}/names/pictures.txt", encoding="utf-8"):
        if "|" in line and not line.startswith("#"):
            id, e = line.rstrip("\n").split("|")
            own[id] = e
except FileNotFoundError:
    pass
rows = []
for t in things.load():
    if t["kept"]:
        continue
    votes = Counter(pic[n] for l in LANGS for n in t["names"][l][:1] if n in pic)
    best = votes.most_common(1)
    e = own.get(t["id"], best[0][0] if best and best[0][1] >= 2 else "")
    rows.append("\t".join([t["id"], t["cat"], e, *("/".join(t["names"][l]) for l in LANGS)]))
for line in open(f"{things.HERE}/names/brands.txt", encoding="utf-8"):
    if not line.startswith("#"):
        id, names, lang = line.rstrip("\n").split("|")
        rows.append(f"@{id}\t{names}\t{lang}")
open(f"{out}/names.tsv", "w", encoding="utf-8").write("\n".join(rows) + "\n")
print(len(rows), "names rows")
