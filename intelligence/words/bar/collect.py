"""Collects the words the word model is measured on, before anything is trained.

Every word comes from somewhere the training data does not: what recipe pages
write (backend/internal/services/testdata/recipes, hand-read), what tills print
(Open Prices receipt photos, read by eye; CC BY-SA 4.0), and names from the
Open Food / Beauty / Products Facts taxonomies (ODbL). None of it is ever
trained on. Prints nothing but counts: a separate reader labels the output.

    python -I collect.py REPO RECEIPTS_JSON OFF_DIR OUT_DIR [EARLIER_JSONL]

With EARLIER_JSONL (an unlabelled.jsonl of before) it collects a smaller second
half nobody has looked at, "fresh", of words that are not in there.
"""
import glob, hashlib, json, os, random, re, sys

repo, receipts, off, out = sys.argv[1:5]
earlier = sys.argv[5] if len(sys.argv) > 5 else None
LANGS = ["en", "de", "fr", "es", "nl"]
rng = random.Random(20261224 if earlier else 20261223)
met = set()
if earlier:
    for line in open(earlier, encoding="utf-8"):
        r = json.loads(line)
        met |= {r["text"].lower()} if "text" in r else {n.lower() for ns in r["names"].values() for n in ns}
new = lambda text: text.lower() not in met


def many(first, fresh):
    return fresh if earlier else first


def split(key):
    if earlier:
        return "fresh"
    return "tune" if hashlib.md5(key.lower().encode()).digest()[0] < 90 else "holdout"


rows = []

# What recipes write.
by_lang = {l: {} for l in LANGS}
corpus = json.load(open(f"{repo}/backend/internal/services/testdata/recipes/corpus.json"))
pages = corpus if isinstance(corpus, list) else next(v for v in corpus.values() if isinstance(v, list))
page_lang = {p["id"]: p.get("lang") or p.get("language") for p in pages}
for path in sorted(glob.glob(f"{repo}/backend/internal/services/testdata/recipes/gold/*.json")):
    r = json.load(open(path))
    site = re.sub(r"-\d+\.json$", "", os.path.basename(path))
    lang = page_lang.get(r["id"])
    for i in r.get("ingredients") or []:
        name = re.sub(r"\([^)]*\)", " ", i["name"]).strip(" ,.;:-")
        name = re.sub(r"\s+", " ", name)
        if not name or len(name.split()) > 4 or re.search(r"\d", name):
            continue
        if new(name):
            by_lang.setdefault(lang, {}).setdefault(name.lower(), (name, site))
print({k: len(v) for k, v in by_lang.items()})
for lang in LANGS:
    names = sorted(by_lang[lang])
    rng.shuffle(names)
    for n in names[:many(100, 40)]:
        rows.append(dict(src="recipe", lang=lang, text=by_lang[lang][n][0], split=split(n)))

# What tills print. The scanner's own halves are kept: no receipt is in both.
till = {l: [] for l in LANGS}
for r in json.load(open(receipts))["receipts"]:
    for line in r["lines"]:
        flags = line[2] if len(line) > 2 else ""
        if "d" in flags or "p" in flags or "t" in flags:
            continue
        if new(line[0]):
            till[r["language"]].append((line[0], split("") if earlier else r["split"]))
for lang in LANGS:
    seen = {}
    for text, half in sorted(set(till[lang])):
        seen.setdefault(text.lower(), (text, half))
    lines = sorted(seen.values())
    rng.shuffle(lines)
    for text, half in lines[:many(50, 25)]:
        rows.append(dict(src="receipt", lang=lang, text=text, split=half))


# Names of things in all five languages, from the taxonomies.
def concepts(path):
    for block in re.split(r"\n\s*\n", open(path, encoding="utf-8").read()):
        names, parents = {}, []
        for line in block.split("\n"):
            m = re.match(r"^<\s*(\w\w):\s*(.+)$", line)
            if m:
                parents.append(m[2].strip())
            m = re.match(r"^(en|de|fr|es|nl):\s*(.+)$", line)
            if m:
                names[m[1]] = [x.strip() for x in m[2].split(",") if x.strip()]
        if all(names.get(l) for l in LANGS):
            yield names, parents


def tree(path):
    every = list(concepts(path))
    up = {}
    for block in re.split(r"\n\s*\n", open(path, encoding="utf-8").read()):
        en = re.search(r"^en:\s*([^,\n]+)", block, re.M)
        ps = re.findall(r"^<\s*en:\s*(.+)$", block, re.M)
        if en:
            up[en[1].strip()] = [p.strip() for p in ps]

    def above(n, seen=()):
        o = set()
        for p in up.get(n, []):
            if p not in seen:
                o |= {p} | above(p, (*seen, p))
        return o

    return [(n, above(n["en"][0])) for n, _ in every]


def take(src, pool, n):
    pool = sorted((c for c in pool if all(new(n) for l in LANGS for n in c[l][:1])), key=lambda c: c["en"][0])
    rng.shuffle(pool)
    for c in pool[:n]:
        rows.append(dict(src=src, names=c, split=split(c["en"][0])))


short = lambda c: all(len(c[l][0].split()) <= 4 and "&" not in c[l][0] for l in LANGS)
take("off_food", [c for c, _ in tree(f"{off}/food_categories.txt") if short(c)], many(170, 60))
take("off_ingredient", [c for c, _ in tree(f"{off}/food_ingredients.txt") if short(c)], many(130, 45))
take("off_beauty", [c for c, _ in tree(f"{off}/beauty_categories.txt") if short(c)], many(60, 25))
home = {"Household Supplies", "Kitchen & Dining", "Personal Care", "Health Care", "Office Supplies",
        "Pet Supplies", "Baby & Toddler", "Lighting", "Hardware", "Party Supplies"}
products = tree(f"{off}/product_categories.txt")
take("off_home", [c for c, up in products if up & home and short(c)], many(260, 90))
take("off_other", [c for c, up in products if not (up & home) and short(c)], many(60, 25))

# Lines that name nothing to buy: chores, and the app's own words.
for path in ["chore_guess_holdout.jsonl", "chore_guess_gold.jsonl"]:
    lines = [json.loads(l) for l in open(f"{repo}/frontend/test/fixtures/{path}") if l.startswith("{")]
    # (The first of these were looked at while the model was made.)
    lines = [l for l in lines[25 if earlier and "gold" in path else 0:] if new(l["name"])]
    rng.shuffle(lines)
    for l in lines[:many(60, 40)]:
        rows.append(dict(src="chore", lang=l["lang"], text=l["name"], split=split(l["name"])))
for lang in LANGS:
    arb = json.load(open(f"{repo}/frontend/lib/l10n/app_{lang}.arb"))
    words = sorted({v for k, v in arb.items() if not k.startswith("@") and isinstance(v, str)
                    and "{" not in v and len(v.split()) <= 3 and 3 < len(v) < 28 and new(v)})
    rng.shuffle(words)
    for w in words[:many(40, 20)]:
        rows.append(dict(src="app", lang=lang, text=w, split=split(w)))

for i, r in enumerate(rows):
    r["n"] = i
os.makedirs(out, exist_ok=True)
rng.shuffle(rows)
with open(f"{out}/unlabelled.jsonl", "w") as f:
    for r in rows:
        if "names" in r:
            r["names"] = {l: r["names"][l][:3] for l in LANGS}
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
from collections import Counter
print(len(rows), Counter((r["src"], r["split"]) for r in rows))
