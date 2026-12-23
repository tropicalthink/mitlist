"""Joins the collected words with the independent reader's labels.

    python -I assemble.py BAR_DIR OFF_DIR FIXTURE_DIR

Something nobody puts on a list can still be a thing, and filing a paper
folding machine under household is no mistake. What is fair for such a row
follows from the branch its taxonomy keeps it in (FAIR), never from the row.
Lines that are no things (chores, an app's words) have no fair category.
"""
import json, re, sys

bar, off, out = sys.argv[1:4]
FOOD = ["produce", "dairy", "meat", "fish", "bakery", "frozen", "beverages", "snacks", "pantry", "spreads",
        "international"]
FAIR = {"Pet Supplies": ["pet"], "Animals & Pet Supplies": ["pet"], "Baby & Toddler": ["baby"],
        "Personal Care": ["personal care", "health"], "Health Care": ["health", "personal care"],
        "Food, Beverages & Tobacco": FOOD, "Plants": ["flowers"], "Lawn & Garden": ["flowers"]}
NOT_HOUSEHOLD = {"Vehicles & Parts", "Software", "Food, Beverages & Tobacco"}
up = {}
for block in re.split(r"\n\s*\n", open(f"{off}/product_categories.txt", encoding="utf-8").read()):
    en = re.search(r"^en:\s*([^,\n]+)", block, re.M)
    if en:
        up[en[1].strip()] = [p.strip() for p in re.findall(r"^<\s*en:\s*(.+)$", block, re.M)]


def branches(name, seen=()):
    found = {name}
    for p in up.get(name, []):
        if p not in seen:
            found |= branches(p, (*seen, name))
    return found


def fair(row):
    if row["src"] in ("off_food", "off_ingredient"):
        return FOOD
    if row["src"] == "off_beauty":
        return ["personal care", "health"]
    if row["src"] not in ("off_home", "off_other"):
        return []
    at = branches(row["names"]["en"][0])
    return ([] if at & NOT_HOUSEHOLD else ["household"]) + [c for b in sorted(at) for c in FAIR.get(b, [])]


labels = {}
for line in open(f"{bar}/labels.tsv", encoding="utf-8"):
    n, buy, c, p, a = (line.rstrip("\n").split("\t") + [""] * 5)[:5]
    labels[int(n)] = (buy, [x for x in c.split("|") if x], [x for x in p.split("|") if x],
                      [x for x in a.split("|") if x])
halves = {}
for line in open(f"{bar}/unlabelled.jsonl", encoding="utf-8"):
    r = json.loads(line)
    buy, c, p, a = labels[r["n"]]
    if buy == "?":
        continue
    texts = [(r["lang"], r["text"])] if "text" in r else [(l, ns[0]) for l, ns in r["names"].items()]
    for lang, text in texts:
        row = {"src": r["src"], "lang": lang, "text": text, "buy": buy == "1"}
        if "names" in r:
            row["thing"] = r["n"]
        if buy == "1":
            row |= {"c": c, "p": p, "a": a}
        elif fair(r):
            row["f"] = fair(r)
        halves.setdefault(r["split"], []).append(row)
for half, rows in halves.items():
    rows.sort(key=lambda r: (r["src"], r["lang"], r["text"]))
    with open(f"{out}/words_bar_{half}.jsonl", "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(half, len(rows), sum(r["buy"] for r in rows))
