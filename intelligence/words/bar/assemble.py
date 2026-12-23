"""Joins the collected words with the independent reader's labels.

    python -I assemble.py BAR_DIR FIXTURE_DIR
"""
import json, os, sys

bar, out = sys.argv[1:3]
labels = {}
for line in open(f"{bar}/labels.tsv", encoding="utf-8"):
    n, buy, c, p, a = (line.rstrip("\n").split("\t") + [""] * 5)[:5]
    labels[int(n)] = (buy, [x for x in c.split("|") if x], [x for x in p.split("|") if x],
                      [x for x in a.split("|") if x])
halves = {"tune": [], "holdout": []}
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
        halves[r["split"]].append(row)
for half, rows in halves.items():
    rows.sort(key=lambda r: (r["src"], r["lang"], r["text"]))
    with open(f"{out}/words_bar_{half}.jsonl", "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    print(half, len(rows), sum(r["buy"] for r in rows))
