"""Turns words into pen strokes: the shopping list on paper in the film.

The letters come from the handwriting font "Nothing You Could Do" (Kimberly
Geswein, SIL Open Font License 1.1). Each letter is thinned to the line a pen
would follow, put in writing order and written anew, so no two of the same
letter are alike and the ink can run along it.

  pip install numpy scikit-image pillow fonttools brotli
  python pen.py font.ttf strokes.json
"""
import json, math, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from skimage.morphology import skeletonize

FONT, OUT = sys.argv[1], sys.argv[2]
LINES = ["12 eggs", "butter", "bread", "apples", "olive oil", "dish soap", "chocolate"]
# Paper units: a tenth of a millimetre on a sheet of 105 x 148 mm.
SIZE, LEFT, TOP, LEADING = 146, 140, 250, 164
PX = 300
font = ImageFont.truetype(FONT, PX)
rng = np.random.default_rng(14)

def strokes_of(ch):
    pad = 120
    im = Image.new("L", (PX * 2, PX * 2 + pad)); ImageDraw.Draw(im).text((pad, pad), ch, font=font, fill=255)
    a = np.array(im) > 110
    sk = skeletonize(a)
    pts = set(map(tuple, np.argwhere(sk)))
    def near(p):
        r, c = p
        four = [q for q in ((r-1,c),(r+1,c),(r,c-1),(r,c+1)) if q in pts]
        diag = [q for q in ((r-1,c-1),(r-1,c+1),(r+1,c-1),(r+1,c+1)) if q in pts and not any(abs(q[0]-f[0])+abs(q[1]-f[1]) == 1 for f in four)]
        return four + diag
    nb = {p: near(p) for p in pts}
    nodes = {p for p in pts if len(nb[p]) != 2}
    edges, used = [], set()
    for n in nodes:
        for q in nb[n]:
            if (n, q) in used: continue
            path = [n, q]; used.add((n, q))
            while path[-1] not in nodes:
                nx = [x for x in nb[path[-1]] if x != path[-2]]
                if not nx: break
                path.append(nx[0])
            used.add((path[-1], path[-2])); edges.append(path)
    seen = {p for e in edges for p in e} | nodes
    rest = pts - seen
    while rest:  # a closed loop without an end: o
        s = min(rest, key=lambda p: (p[0] - p[1] * .6)); path = [s]; rest.discard(s)
        while True:
            nx = [x for x in nb[path[-1]] if x in rest]
            if not nx: break
            if len(path) == 1: nx.sort(key=lambda p: p[1])  # to the left first, as a hand does
            path.append(nx[0]); rest.discard(nx[0])
        path.append(s); edges.append(path)
    # Specks the thinning leaves at the ends of a thick line.
    deg = {}
    for e in edges:
        for p in (e[0], e[-1]): deg[p] = deg.get(p, 0) + 1
    edges = [e for e in edges if len(e) > 16 or (len(edges) > 1 and deg.get(e[0], 0) > 1 and deg.get(e[-1], 0) > 1) or (deg.get(e[0]) == 1 and deg.get(e[-1]) == 1 and len(e) > 2)]
    # Junctions a few pixels apart are one place.
    left = [np.array(e, float) for e in edges]
    out = []
    def tangent(e, end):
        k = min(18, len(e) - 1); v = (e[-1] - e[-1 - k]) if end else (e[0] - e[k])
        return v / (np.linalg.norm(v) + 1e-9)
    while left:
        ends = [(i, side) for i in range(len(left)) for side in (0, 1)]
        def loose(i, side):
            p = left[i][-1 if side else 0]
            return not any(np.linalg.norm(p - o[k]) < 9 for j, o in enumerate(left) if j != i for k in (0, -1))
        free = [x for x in ends if loose(*x)] or ends
        i, side = min(free, key=lambda x: .5 * left[x[0]][-1 if x[1] else 0][1] + left[x[0]][-1 if x[1] else 0][0])  # from the top, a little to the left
        cur = left.pop(i); cur = cur[::-1] if side else cur
        while True:
            d, best = tangent(cur, True), None
            for j, o in enumerate(left):
                for side in (0, 1):
                    if np.linalg.norm(o[-1 if side else 0] - cur[-1]) < 9:
                        score = float(np.dot(d, -tangent(o, bool(side))))
                        if best is None or score > best[0]: best = (score, j, side)
            if best is None or best[0] < -.55: break
            o = left.pop(best[1]); cur = np.vstack([cur, o[::-1] if best[2] else o])
        out.append(cur)
    # The stem of a t goes on where the bar crossed it.
    again = True
    while again:
        again = False
        for i in range(len(out)):
            for j in range(len(out)):
                if i == j or again: continue
                gap = out[j][0] - out[i][-1]
                if np.linalg.norm(gap) < 34 and float(np.dot(tangent(out[i], True), -tangent(out[j], False))) > .86:
                    out[i] = np.vstack([out[i], out[j]]); out.pop(j); again = True; break
            if again: break
    out.sort(key=lambda s: (len(s) < 40, s[:, 1].min() + .2 * s[0][1]))
    if ch == "t": out.sort(key=lambda s: -np.ptp(s[:, 0]))  # the stem, then its bar
    return [np.stack([(s[:, 1] - pad) / PX, (s[:, 0] - pad) / PX], 1) for s in out], font.getlength(ch) / PX

def smooth(p, k):
    if len(p) < 6: return p
    n = int(min(k * 3, len(p) - 1)); x = np.arange(-n, n + 1); g = np.exp(-x * x / (2 * k * k)); g /= g.sum()
    padded = np.vstack([2 * p[0] - p[n:0:-1], p, 2 * p[-1] - p[-2:-n-2:-1]])
    return np.stack([np.convolve(padded[:, i], g, "valid") for i in (0, 1)], 1)

def resample(p, step):
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    n = max(2, int(d[-1] / step) + 1); t = np.linspace(0, d[-1], n)
    return np.stack([np.interp(t, d, p[:, i]) for i in (0, 1)], 1), d[-1]

kept, lines = {}, []
for li, line in enumerate(LINES):
    x, y0 = LEFT + rng.normal(0, 7), TOP + li * LEADING + rng.normal(0, 4)
    drift, size = rng.normal(-.012, .008), SIZE * (1 + rng.normal(0, .02))
    made = []
    for i, ch in enumerate(line):
        if ch == " ": x += size * .30; continue
        if ch not in kept: kept[ch] = strokes_of(ch)
        shapes, adv = kept[ch]
        s = size * (1 + rng.normal(0, .028)); lean = rng.normal(0, .035); dy = rng.normal(0, 2.4); turn = rng.normal(0, .02)
        for p in shapes:
            q = smooth(p, 7) * s
            q = np.stack([q[:, 0] - q[:, 1] * lean, q[:, 1]], 1)
            q = q @ np.array([[math.cos(turn), math.sin(turn)], [-math.sin(turn), math.cos(turn)]])
            q, length = resample(q, 2.2)
            wob = np.cumsum(rng.normal(0, .22, q.shape), 0); wob -= np.linspace(wob[0], wob[-1], len(q)); q = q + smooth(wob, 4)
            v = np.linalg.norm(np.gradient(q, axis=0), axis=1); a = np.unwrap(np.arctan2(*np.gradient(q, axis=0).T[::-1]))
            bend = np.abs(np.gradient(a)) if len(q) > 3 else np.zeros(len(q))
            speed = 1 / (1 + 5 * np.convolve(bend, np.ones(5) / 5, "same")[:len(q)])  # slow in a turn
            t = np.linspace(0, 1, len(q)); w = 6.0 * (1.12 - .34 * speed) * (1 + .05 * np.sin(np.arange(len(q)) * .31 + rng.uniform(0, 6)))
            if length > 14: w *= np.minimum(1, .62 + t * 6) * np.minimum(1, .45 + (1 - t) * 5)
            gx, gy = x + q[:, 0], y0 - size * .72 + dy + q[:, 1]
            gy = gy + (gx - LEFT) * drift
            made.append({"p": [[round(float(a), 1), round(float(b), 1), round(float(c), 2)] for a, b, c in zip(gx, gy, w)], "n": round(float(length), 1), "v": round(float(np.mean(speed)), 3)})
        x += adv * s * (.93 + rng.normal(0, .02)) + (size * .07 if line[i:i + 2] == "ol" else 0)
    lines.append({"text": line, "strokes": made})
json.dump({"size": [1050, 1480], "lines": lines}, open(OUT, "w"), separators=(",", ":"))
print(sum(len(l["strokes"]) for l in lines), "strokes")
