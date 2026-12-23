"""Everything the word model learns from, as one table.

    python corpus.py REPO DATA_DIR      writes DATA_DIR/corpus.jsonl

Sources: names/ and the picture words of the app (ours), the retired catalogue
(ours), Wikidata (CC0), USDA FoodData Central (public domain), Wikidata
lexemes (CC0). The bar (bar/) is never read here.
"""
import csv, glob, json, os, re, subprocess, sys
from collections import defaultdict

import things
from things import CATEGORIES, LANGS, fold

repo, data = sys.argv[1:3]
rows = []  # text, lang, allowed categories ([] unknown, ["none"] nothing to buy), group, weight, src


def add(text, lang, cats, group, weight, src):
    if 1 < len(fold(text)) <= 48:
        rows.append(dict(t=text, l=lang, c=cats, g=group, w=weight, s=src))


FOOD = CATEGORIES[:11]
ts = things.load()
known = set()
for t in ts:
    for l in LANGS:
        for n in t["names"][l]:
            if not t["kept"]:
                known.add(fold(n))
                add(n, l, [t["cat"]], "t:" + t["id"], 6 if t["rank"] < 389 else 4, "names")
            else:
                # The old catalogue files half its things oddly: a hint only.
                broad = [t["cat"]] if t["cat"] in ("household", "personal care", "baby", "pet", "health", "flowers",
                                                   "beverages", "bakery", "frozen", "fish") else []
                add(n, l, broad or FOOD, "t:" + t["id"], 1, "kept")
for line in open(f"{things.HERE}/names/brands.txt", encoding="utf-8"):
    if line.startswith("#"):
        continue
    id, names, _ = line.rstrip("\n").split("|")
    cat = next((t["cat"] for t in ts if t["id"] == id), None)
    for n in names.split("/"):
        if cat:
            known.add(fold(n))
            add(n, "", [cat], "", 3, "brands")

# The picture table's own words, with the category of the picture.
s = open(f"{repo}/frontend/lib/utils/item_glyph_words.dart", encoding="utf-8").read()
s = s[s.index("const _glyphWords"):]
for m in re.finditer(r"ItemGlyph\(\s*'([^']*)',\s*'([^']*)'\),\s*((?:'[^']*'\s*|\"[^\"]*\"\s*)+)", s):
    for w in "".join(a or b for a, b in re.findall(r"'([^']*)'|\"([^\"]*)\"", m[3])).split("|"):
        if fold(w) not in known:
            cats = FOOD if m[2] in FOOD else [m[2]]
            add(w, "", cats, "", 1.5, "pictures")

items = {}
for path in glob.glob(f"{data}/wd/Q*.json"):
    d = json.load(open(path, encoding="utf-8"))
    for i, e in d["items"].items():
        it = items.setdefault(i, dict(links=e["links"], names=e["names"], kinds=set()))
        it["kinds"].add(d["kind"])
SPECIFIC = {"spreads", "bakery", "dairy", "fish", "baby", "pet", "frozen"}
for i, it in items.items():
    kinds = it["kinds"]
    if "neg" in kinds and len(kinds) > 1:
        kinds = kinds - {"neg"}
    if kinds == {"neg"}:
        cats = ["none"]
    else:
        cats = sorted(kinds - {"food?"}) or FOOD
        if "food?" in kinds and len(cats) > 3:
            cats = FOOD
    fame = 0.4 if it["links"] < 5 else 0.8 if it["links"] < 25 else 1.2
    if cats == ["none"]:
        fame *= 0.7
    for l, ns in it["names"].items():
        for k, n in enumerate(ns[:4]):
            if re.search(r"\d{3}|[()]", n) or len(n.split()) > 5 or (len(n) <= 3 and k):
                continue
            if fold(n) in known:
                continue
            add(n, l, cats, "w:" + i, fame if k == 0 else fame / 2, "wikidata")

USDA = {"Dairy and Egg Products": ["dairy"], "Spices and Herbs": ["pantry", "produce"], "Baby Foods": ["baby"],
        "Fats and Oils": ["pantry"], "Poultry Products": ["meat"], "Soups, Sauces, and Gravies": ["pantry"],
        "Sausages and Luncheon Meats": ["meat"], "Breakfast Cereals": ["pantry"], "Fruits and Fruit Juices": ["produce", "beverages", "pantry"],
        "Pork Products": ["meat"], "Vegetables and Vegetable Products": ["produce", "pantry", "frozen"], "Nut and Seed Products": ["snacks", "pantry"],
        "Beef Products": ["meat"], "Beverages": ["beverages"], "Finfish and Shellfish Products": ["fish"],
        "Legumes and Legume Products": ["pantry", "produce"], "Lamb, Veal, and Game Products": ["meat"], "Baked Products": ["bakery", "snacks"],
        "Sweets": ["snacks", "pantry", "spreads"], "Cereal Grains and Pasta": ["pantry"], "Snacks": ["snacks"]}
sr = glob.glob(f"{data}/usda/sr/*/")[0]
cat = {r["id"]: r["description"] for r in csv.DictReader(open(sr + "food_category.csv"))}
seen = set()
for r in csv.DictReader(open(sr + "food.csv")):
    c = USDA.get(cat[r["food_category_id"]])
    parts = [p.strip() for p in r["description"].split(",")]
    if not c or not parts[0]:
        continue
    for text in {parts[0], " ".join(reversed(parts[:2]))}:
        if text.lower() not in seen and len(text.split()) <= 4:
            seen.add(text.lower())
            add(text.lower(), "en", c, "", 0.4, "usda")

# What names are made of: any food with any head.
heads = [l.rstrip("\n").split("|") for l in open(f"{things.HERE}/names/heads.txt", encoding="utf-8") if not l.startswith("#")]
pools = defaultdict(list)
for l in open(f"{things.HERE}/names/pools.txt", encoding="utf-8"):
    if not l.startswith("#"):
        k, *names = l.rstrip("\n").split("|")
        pools[k].append(names)
edible = {"produce", "snacks", "pantry", "dairy", "fish", "meat", "beverages"}
for t in ts:
    if not t["kept"] and t["cat"] in edible and all(t["names"][l] for l in LANGS) and len(t["names"]["en"][0].split()) < 3:
        pools["food"].append([t["names"][l][0] for l in LANGS])
import random
rng = random.Random(5)
taken = {fold(r["t"]) for r in rows}
for k, cat, emoji, *hs in heads:
    pool = pools[k]
    for x in rng.sample(pool, min(len(pool), 45 if k == "food" else 30)):
        key = "h:" + hs[0] + ":" + k + ":" + x[0]
        for l, h, w in zip(LANGS, hs, x):
            w0 = w[:-1] if w.endswith("s") and l == "en" and not w.endswith("ss") else w
            if l == "en":
                n = f"{w0} {h}"
            elif l in ("de", "nl"):
                n = (w if w.endswith("-") else w) + (h if " " not in w else " " + h)
                if l == "de" and k == "food" and w.endswith("e") and rng.random() < .6:
                    n = w + "n" + h
            else:
                n = f"{h} {w.lower()}"
            if fold(n) not in taken:
                add(n, l, [cat], key, .35, "made")
                if emoji:
                    rows[-1]["p"] = emoji

for l in open(f"{things.HERE}/names/chores.txt", encoding="utf-8"):
    if l.startswith("#"):
        continue
    lang, does, what = l.rstrip("\n").split("|")
    does, what = does.split(","), what.split(",")
    for d in does:
        add(d, lang, ["none"], "", 1.5, "to do")
        for w in rng.sample(what, 14):
            n = f"{w} {d}" if lang in ("de", "nl") else f"{d} {w}"
            add(n, lang, ["none"], "", .6, "to do")
            if lang in ("en", "nl", "de") and rng.random() < .4:
                add(n.replace("the ", "") if lang == "en" else f"{'de' if lang == 'nl' else 'die'} {n}", lang, ["none"], "", .5, "to do")

positive = {fold(r["t"]) for r in rows if r["c"] != ["none"]}
for l in open(f"{things.HERE}/names/nothing.txt", encoding="utf-8"):
    if l.startswith("#"):
        continue
    lang, words = l.rstrip("\n").split("|")
    for w in words.split(","):
        if fold(w) not in positive:
            add(w, lang, ["none"], "", 1.2, "to do")
for path in glob.glob(f"{data}/wd/lex_*.json"):
    _, lang, kind = os.path.basename(path)[:-5].split("_")
    for n in json.load(open(path, encoding="utf-8")):
        if fold(n) not in positive and len(n) > 2:
            add(n, lang, ["none"], "", 0.35 if kind != "noun" else 0.12, "lex_" + kind)
s = open(f"{repo}/frontend/lib/utils/chore_catalog.dart", encoding="utf-8").read()
for a, b in re.findall(r"'([^'\n]{4,40})'|\"([^\"\n]{4,40})\"", s):
    n = a or b
    if " " in n and not n.startswith("package") and fold(n) not in positive and "/" not in n:
        add(n, "", ["none"], "", 1, "chores")

os.makedirs(f"{data}/build", exist_ok=True)
uniq = sorted({r["t"] for r in rows if r["c"] != ["none"]})
open(f"{data}/build/teach.txt", "w").write("\n".join(uniq))
subprocess.run(["dart", f"{things.HERE}/teach_pictures.dart", f"{data}/build/teach.txt", f"{data}/build/taught.tsv"], check=True)
pic = {}
for line in open(f"{data}/build/taught.tsv", encoding="utf-8"):
    t, e, c = line.rstrip("\n").split("\t")
    pic[t] = (e, c)
with open(f"{data}/build/corpus.jsonl", "w", encoding="utf-8") as f:
    for r in rows:
        if r["c"] != ["none"] and "p" not in r and r["t"] in pic:
            r["p"] = pic[r["t"]][0]
        f.write(json.dumps(r, ensure_ascii=False) + "\n")
from collections import Counter
print(len(rows), Counter(r["s"] for r in rows), len(uniq), len(pic))
with open(f"{data}/build/trained_words.txt", "w") as f:
    f.write("\n".join(sorted({fold(r["t"]) for r in rows if r["c"] != ["none"]})))
