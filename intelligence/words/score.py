"""A trained model on the bar, before it is wired in: category and picture alone.

    python score.py FIXTURES TRAINED_WORDS MODEL.npz...

Tune half only. The holdout is for a finished model (frontend/test/words).
"""
import json, sys
import numpy as np
from features import features
from things import CATEGORIES, fold

fx, trained, *models = sys.argv[1:]
trained = set(open(trained).read().split("\n"))
rows = [json.loads(l) for l in open(f"{fx}/words_bar_tune.jsonl", encoding="utf-8")]


def soft(z):
    e = np.exp(z - z.max(1, keepdims=True))
    return e / e.sum(1, keepdims=True)


def run(m, texts):
    """Category and picture chances, with the table in 8 bits as shipped."""
    T = m["table"]
    sc = np.abs(T).max() / 127
    T = np.round(T / sc) * sc
    y, x = features(texts, len(T))
    h = np.zeros((len(texts), T.shape[1]))
    np.add.at(h, y, T[x])
    h /= np.sqrt(np.maximum(np.bincount(y, minlength=len(texts)), 1))[:, None]
    g = h
    if "wide0" in m:
        g = h + np.maximum(h @ m["wide0"].T + m["wide1"], 0) @ m["wide2"].T + m["wide3"]
    return soft(g @ m["cat_w"].T + m["cat_b"]), soft(g @ m["pic_w"].T + m["pic_b"])


def at(right, conf, limit):
    """Most right answers with at most limit wrong ones, and where."""
    o = np.argsort(-conf)
    r, w = np.cumsum(right[o]) / len(o), np.cumsum(~right[o]) / len(o)
    k = np.searchsorted(w, limit, side="right") - 1
    return r[k], conf[o][k]


if __name__ == "__main__":
    word = np.array([r["buy"] and r["src"] != "receipt" for r in rows])
    till = np.array([r["buy"] and r["src"] == "receipt" for r in rows])
    new = word & np.array([fold(r["text"]) not in trained for r in rows])
    no = ~np.array([r["buy"] for r in rows])
    for path in models:
        m = np.load(path)
        pc, pp = run(m, [r["text"] for r in rows])
        b, conf = pc[:, :17].argmax(1), pc[:, :17].max(1)
        ok = np.array([CATEGORIES[b[i]] in r["c"] for i, r in enumerate(rows)])
        pics = list(m["pics"])
        q, qc = pp[:, :-1].argmax(1), pp[:, :-1].max(1)
        pok = np.array([pics[q[i]] in r["p"] for i, r in enumerate(rows)])
        out = [path.split("/")[-1]]
        for name, s in (("words", word), ("unseen", new), ("till", till)):
            for lim in (.05, .09):
                r, th = at(ok[s], conf[s], lim)
                out.append(f"{name}@{int(lim*100)} {100*r:.1f} (>{th:.2f}, nothing {100*np.mean(conf[no] >= th):.0f})")
        for lim in (.10, .20, .27):
            r, th = at(pok[word], qc[word], lim)
            out.append(f"pic@{int(lim*100)} {100*r:.1f} (>{th:.2f})")
        print(" | ".join(out), flush=True)
