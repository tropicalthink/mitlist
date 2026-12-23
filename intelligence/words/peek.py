"""What a model gets wrong on the tune half (never the holdout)."""
import json, sys, random
sys.argv = [sys.argv[0], *sys.argv[1:]]
import numpy as np
from features import features
from things import CATEGORIES, fold
m = np.load(sys.argv[1]); rows = [json.loads(l) for l in open(f"{sys.argv[2]}/words_bar_tune.jsonl", encoding="utf-8")]
th = float(sys.argv[3]); T = m["table"]; pics = list(m["pics"])
y, x = features([r["text"] for r in rows], len(T))
h = np.zeros((len(rows), T.shape[1])); np.add.at(h, y, T[x]); h /= np.sqrt(np.bincount(y, minlength=len(rows)))[:, None]
soft = lambda z: (lambda e: e / e.sum(1, keepdims=True))(np.exp(z - z.max(1, keepdims=True)))
pc = soft(h @ m["cat_w"].T + m["cat_b"]); pp = soft(h @ m["pic_w"].T + m["pic_b"])
C = [*CATEGORIES, "none"]; out = {"cat": [], "pic": [], "nothing": []}
for i, r in enumerate(rows):
    if r["src"] == "receipt": continue
    b = pc[i, :17].argmax(); q = pp[i].argmax()
    if not r["buy"]:
        if pc[i, b] >= th: out["nothing"].append(f'{r["lang"]} {r["text"]}: {C[b]} {pc[i,b]:.2f}')
        continue
    if pc[i, b] >= th and C[b] not in r["c"]: out["cat"].append(f'{r["lang"]} {r["text"]}: {C[b]} {pc[i,b]:.2f} want {r["c"]}')
    if q < len(pics) and pp[i, q] >= th and pics[q] not in r["p"]: out["pic"].append(f'{r["text"]}: {pics[q]} want {"".join(r["p"])}')
random.seed(int(sys.argv[4]) if len(sys.argv) > 4 else 0)
for k, v in out.items(): print("##", k, len(v)); print("\n".join(random.sample(v, min(45, len(v)))))
