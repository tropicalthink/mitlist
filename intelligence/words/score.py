"""A trained model on the bar, before it is wired in: category and picture alone.

    python score.py FIXTURES TRAINED_WORDS MODEL.npz...

Tune half only. The holdout is for a finished model (frontend/test/words).
"""
import json, os, sys
import numpy as np
from features import features
from things import CATEGORIES, LANGS, fold, load

fx, trained, *models = sys.argv[1:]
trained = set(open(trained).read().split("\n"))
rows = [json.loads(l) for l in open(f"{fx}/words_bar_tune.jsonl", encoding="utf-8")]


def soft(z):
    e = np.exp(z - z.max(1, keepdims=True))
    return e / e.sum(1, keepdims=True)


def run(m, texts):
    """Category and picture chances, with the table in 8 bits as shipped."""
    T = m["table"]
    if os.environ.get("BITS") == "4":
        sc = np.abs(T).max(1, keepdims=True) / 7 + 1e-12
    else:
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


def forms(name):
    """As frontend/test/words/bar.dart judges two names the same."""
    f = fold(name)
    out = {f}
    for end in ("s", "es", "n", "en", "x", "er", "e"):
        if len(f) > len(end) + 2 and f.endswith(end):
            out.add(f[:-len(end)])
    if f.endswith("ies"):
        out.add(f[:-3] + "y")
    return out


def place(m, texts):
    T = m["table"]
    y, x = features(texts, len(T))
    h = np.zeros((len(texts), T.shape[1]))
    np.add.at(h, y, T[x])
    return h / (np.linalg.norm(h, axis=1, keepdims=True) + 1e-9)


def nearest(m, ts, texts):
    """The likest thing by where its names lie, and how like."""
    names = [(i, n) for i, t in enumerate(ts) for l in LANGS for n in t["names"][l]]
    v = np.zeros((len(ts), m["table"].shape[1]))
    np.add.at(v, [i for i, _ in names], place(m, [n for _, n in names]))
    v /= np.linalg.norm(v, axis=1, keepdims=True)
    s = place(m, texts) @ v.T
    return s.argmax(1), s.max(1), np.argsort(-s, 1)[:, :4]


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
    ts = [t for t in load() if not t["kept"]]
    names = [[set().union(*(forms(n) for n in t["names"][l]), set()) for l in LANGS] for t in ts]

    def same(r, t):
        return bool(names[t][0] & set().union(*(forms(a) for a in r.get("a", [])), set())
                    or names[t][LANGS.index(r["lang"])] & forms(r["text"]))

    has = np.array([r["buy"] and any(same(r, t) for t in range(len(ts))) for r in rows])
    print(f"tune words the list has {100 * has[word].mean():.1f}, unseen ones {100 * has[new].mean():.1f}")
    for path in models:
        m = np.load(path)
        pc, pp = run(m, [r["text"] for r in rows])
        b, conf = pc[:, :17].argmax(1), pc[:, :17].max(1)
        ok = np.array([CATEGORIES[b[i]] in r.get("c", ()) for i, r in enumerate(rows)])
        pics = list(m["pics"])
        q, qc = pp[:, :-1].argmax(1), pp[:, :-1].max(1)
        pok = np.array([pics[q[i]] in r.get("p", ()) for i, r in enumerate(rows)])
        out = [path.split("/")[-1]]
        for name, s in (("words", word), ("unseen", new), ("till", till)):
            for lim in (.05, .09):
                r, th = at(ok[s], conf[s], lim)
                out.append(f"{name}@{int(lim*100)} {100*r:.1f} (>{th:.2f}, nothing {100*np.mean(conf[no] >= th):.0f})")
        none = np.array([r["src"] in ("app", "chore") for r in rows])
        for th in (.9, .95):
            out.append(f"at {th}: words {100*np.mean((ok & (conf >= th))[word]):.1f}/{100*np.mean((~ok & (conf >= th))[word]):.1f}, "
                       f"till {100*np.mean((ok & (conf >= th))[till]):.1f}/{100*np.mean((~ok & (conf >= th))[till]):.1f}, "
                       f"no goods wrong {100*np.mean(conf[none] >= th):.1f}, unlisted {100*np.mean(conf[no & ~none] >= th):.1f}")
        for lim in (.10, .20, .27):
            r, th = at(pok[word], qc[word], lim)
            out.append(f"pic@{int(lim*100)} {100*r:.1f} (>{th:.2f})")
        n1, ns, n4 = nearest(m, ts, [r["text"] for r in rows])
        nok = np.array([r["buy"] and same(r, n1[i]) for i, r in enumerate(rows)])
        four = np.array([r["buy"] and any(same(r, t) for t in n4[i]) for i, r in enumerate(rows)])
        for lim in (.01, .05):
            r, th = at(nok[new], ns[new], lim)
            out.append(f"near unseen@{int(lim*100)} {100*r:.1f} (>{th:.2f}, nothing {100*np.mean(ns[no] >= th):.0f})")
        out.append(f"near all {100*nok[new].mean():.1f} in 4 {100*four[new].mean():.1f}")
        print(" | ".join(out), flush=True)
