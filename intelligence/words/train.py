"""Trains the word model on the CPU and writes it.

    python train.py DATA_DIR OUT [--buckets 16384 --dim 48 --steps 6000]
"""
import argparse, json, random, sys, time

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from features import features
from things import CATEGORIES, fold

ap = argparse.ArgumentParser()
ap.add_argument("data"); ap.add_argument("out")
ap.add_argument("--buckets", type=int, default=16384)
ap.add_argument("--dim", type=int, default=48)
ap.add_argument("--steps", type=int, default=5000)
ap.add_argument("--batch", type=int, default=768)
ap.add_argument("--hidden", type=int, default=0)
ap.add_argument("--same", type=float, default=0.5)
ap.add_argument("--lr", type=float, default=0.01)
ap.add_argument("--till", type=float, default=0.08)
ap.add_argument("--nothing", type=float, default=0.08, help="share of to-do lines and other words that are nothing to buy")
ap.add_argument("--noun", type=float, default=0.02)
ap.add_argument("--seed", type=int, default=1)
a = ap.parse_args()
torch.manual_seed(a.seed); np.random.seed(a.seed); random.seed(a.seed)
torch.set_num_threads(4)

rows = [json.loads(l) for l in open(f"{a.data}/build/corpus.jsonl", encoding="utf-8")]
NONE = len(CATEGORIES)
pics = sorted({r["p"] for r in rows if "p" in r})
KIND = len(pics)
cat_ix = {c: i for i, c in enumerate(CATEGORIES)} | {"none": NONE}
allowed = np.zeros((len(rows), NONE + 1), np.float32)
pic = np.full(len(rows), -1)
weight = np.zeros(len(rows), np.float32)
groups = {}
texts = []
for i, r in enumerate(rows):
    texts.append(fold(r["t"]))
    for c in r["c"]:
        allowed[i, cat_ix[c]] = 1
    pic[i] = pics.index(r["p"]) if "p" in r else KIND if r["s"] in ("names", "brands", "made") else -1
    weight[i] = r["w"]
    if r["g"]:
        groups.setdefault(r["g"], []).append(i)
text_id = np.unique(np.array(texts), return_inverse=True)[1]
groups = [g for g in groups.values() if len({texts[i] for i in g}) > 1]
gw = np.array([max(weight[i] for i in g) for g in groups], np.float64); gw /= gw.sum()
# How often each source is read, whatever its size.
SHARE = {"names": .26, "kept": .05, "brands": .005, "pictures": .08, "wikidata": .32, "usda": .01, "made": .07,
         "to do": a.nothing, "chores": .005, "wikidata none": .14, "lex": .04, "noun": a.noun}
p = weight.astype(np.float64)
source = np.array([("noun" if r["s"] == "lex_noun" else "lex") if r["s"].startswith("lex") else r["s"] + (" none" if r["s"] == "wikidata" and r["c"] == ["none"] else "")
                   for r in rows])
for k, share in SHARE.items():
    if (source == k).any():
        p[source == k] *= share / p[source == k].sum()
p /= p.sum()
print(len(rows), "rows", len(groups), "groups", len(pics), "pictures", flush=True)

NEAR = dict(a="sqz", b="vn", c="xv", d="sf", e="wr", f="dg", g="fh", h="gj", i="uo", j="hk", k="jl", l="k", m="n", n="bm",
            o="ip", p="o", q="wa", r="et", s="ad", t="ry", u="yi", v="cb", w="qe", x="zc", y="tuz", z="xy")
EXTRA = ("bio fresh frische frisch organic frais fraiche verse vers fresco fresca klein gross small large groot petit "
         "grande vegan light rewe aldi lidl edeka tesco carrefour jumbo ah stuck pack pck kg g ml cl x st dose glas "
         "bunch tin jar bag paquet boite blik zak lata bote ja k classic marque own brand ohne avec zonder sin").split()


def slip(t):
    if len(t) < 5:
        return t
    at = random.randrange(1, len(t) - 1)
    k = random.random()
    if k < .25: return t[:at] + t[at + 1:]
    if k < .5: return t[:at] + t[at] + t[at:]
    if k < .75: return t[:at] + t[at + 1] + t[at] + t[at + 2:]
    return t[:at] + random.choice(NEAR.get(t[at], t[at])) + t[at + 1:]


def till(t):
    """As a till prints it: words cut short, vowels gone, a brand or a size beside them."""
    ws = t.split()
    out = []
    for w in ws:
        k = random.random()
        if len(w) > 5 and k < .45:
            w = w[:random.randrange(3, min(len(w), 8))]
        elif len(w) > 5 and k < .6:
            w = w[0] + "".join(c for c in w[1:] if c not in "aeiou")
        out.append(w)
    for _ in range(random.randrange(3)):
        out.insert(random.choice([0, len(out)]), random.choice(EXTRA))
    return " ".join(out)


def vary(t):
    if random.random() < a.till:
        return till(t)
    k = random.random()
    if k < .22: t = slip(t)
    elif k < .25: t = slip(slip(t))
    elif k < .29 and len(t) > 7: t = t[:random.randrange(5, len(t))]
    k = random.random()
    if k < .05: t = random.choice(EXTRA) + " " + t
    elif k < .09: t = t + " " + random.choice(EXTRA)
    elif k < .11: t = t.replace(" ", "")
    return t


letters = "eeeeennnnrrrssstttiiiaaaaooolllduucmmpghbkvfzwyjxq"


def junk():
    if random.random() < .5:
        return " ".join("".join(random.choice(letters) for _ in range(random.randrange(3, 10))) for _ in range(random.randrange(1, 3)))
    w = list(random.choice(texts)); random.shuffle(w)
    return " ".join("".join(w).split())


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.table = nn.EmbeddingBag(a.buckets, a.dim, mode="sum")
        nn.init.normal_(self.table.weight, std=0.05)
        self.cat = nn.Linear(a.dim, NONE + 1)
        self.pic = nn.Linear(a.dim, KIND + 1)
        self.wide = nn.Sequential(nn.Linear(a.dim, a.hidden), nn.ReLU(), nn.Linear(a.hidden, a.dim)) if a.hidden else None
        self.log_t = nn.Parameter(torch.tensor(2.5))

    def forward(self, ts):
        y, x = features(ts, a.buckets, folded=True)
        n = np.bincount(y, minlength=len(ts))
        off = np.concatenate([[0], np.cumsum(n)[:-1]])
        s = self.table(torch.from_numpy(x), torch.from_numpy(off))
        return s / torch.from_numpy(np.sqrt(np.maximum(n, 1)).astype(np.float32))[:, None]


    def heads(self, h):
        if self.wide is not None:
            h = h + self.wide(h)
        return self.cat(h), self.pic(h)


net = Net()
opt = torch.optim.Adam(net.parameters(), lr=a.lr)
sched = torch.optim.lr_scheduler.LambdaLR(opt, lambda s: min(1, s / 200) * (1 - s / a.steps) + 0.01)
allowed_t = torch.from_numpy(allowed)
start = time.time()
NJ = a.batch // 24


def loss_of(h, at):
    ca, pi = net.heads(h)
    al = allowed_t[at]
    lp = F.log_softmax(ca, 1)
    lc = -torch.logsumexp(lp + torch.log(al * .97 + .03 / (NONE + 1)), 1).mean()
    pt = torch.from_numpy(pic[at])
    m = pt >= 0
    lpic = F.cross_entropy(pi[m], pt[m], label_smoothing=.03)
    return lc, lpic


for step in range(a.steps):
    at = np.random.choice(len(rows), a.batch, p=p)
    ts = [vary(texts[i]) for i in at] + [junk() for _ in range(NJ)]
    h = net(ts)
    lc, lpic = loss_of(h[:a.batch], at)
    lj = F.cross_entropy(net.heads(h[a.batch:])[0], torch.full((NJ,), NONE))
    ga = np.random.choice(len(groups), a.batch // 2, p=gw, replace=False)
    pair = [random.sample(groups[g], 2) for g in ga]
    ia = np.array([x for x, _ in pair]); ib = np.array([x for _, x in pair])
    ha = net([vary(texts[i]) for i in ia]); hb = net([texts[i] for i in ib])
    sim = F.normalize(ha, dim=1) @ F.normalize(hb, dim=1).T * net.log_t.exp()
    clash = torch.from_numpy((text_id[ia][:, None] == text_id[ib][None]) & ~np.eye(len(ia), dtype=bool))
    sim = sim.masked_fill(clash, -1e4)  # two groups may hold the same word: no enemies
    tgt = torch.arange(len(pair))
    ls = (F.cross_entropy(sim, tgt) + F.cross_entropy(sim.T, tgt)) / 2
    lc2, lp2 = loss_of(hb, ib)
    loss = lc + lpic + .06 * lj + a.same * ls + .3 * (lc2 + lp2)
    opt.zero_grad(); loss.backward(); opt.step(); sched.step()
    if step % 500 == 499:
        print(step + 1, f"cat {lc:.3f} pic {lpic:.3f} same {ls:.3f} junk {lj:.3f} {time.time() - start:.0f}s", flush=True)

T = net.table.weight.detach().numpy()
np.savez(a.out, table=T, cat_w=net.cat.weight.detach().numpy(), cat_b=net.cat.bias.detach().numpy(),
         pic_w=net.pic.weight.detach().numpy(), pic_b=net.pic.bias.detach().numpy(), pics=np.array(pics),
         **({f"wide{i}": p.detach().numpy() for i, p in enumerate(net.wide.parameters())} if a.hidden else {}))
