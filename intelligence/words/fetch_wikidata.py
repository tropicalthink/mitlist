"""Names of things people eat, drink and keep at home, from Wikidata (CC0).

Walks the subclass tree under each root below and keeps every item's label and
aliases in five languages with the root it was found under. One polite request
at a time. Output is cached outside the repository.

    python -I fetch_wikidata.py OUT_DIR
"""
import json, os, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fetch_wikidata_ask import ask

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
LANGS = ["en", "de", "fr", "es", "nl"]

# (root, what a thing under it is: a category of ours, or a note for the builder)
ROOTS = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "wikidata_roots.json")))


for root, kind, how, least in ROOTS:
    path = f"{out}/{root}.json"
    if os.path.exists(path):
        continue
    # "sub": subclasses; "inst": also instances of subclasses.
    step = "wdt:P279*" if how == "sub" else "wdt:P31?/wdt:P279*"
    ids = ask(f"SELECT DISTINCT ?i ?n WHERE {{ ?i {step} wd:{root}; wikibase:sitelinks ?n. "
              f"FILTER(?n >= {least}) }}")
    if ids is None:
        print("FAILED", root, kind, flush=True)
        continue
    links = {b["i"]["value"].rsplit("/", 1)[1]: int(b["n"]["value"]) for b in ids}
    q = [i for i in links if i.startswith("Q")]
    names = {}
    for at in range(0, len(q), 350):
        part = " ".join("wd:" + i for i in q[at:at + 350])
        langs = ",".join(f'"{l}"' for l in LANGS)
        rows = ask(f"SELECT ?i ?p ?l WHERE {{ VALUES ?i {{ {part} }} VALUES ?p {{ rdfs:label skos:altLabel }} "
                   f"?i ?p ?l. FILTER(LANG(?l) IN ({langs})) }}")
        for b in rows or []:
            i = b["i"]["value"].rsplit("/", 1)[1]
            l = b["l"]["xml:lang"]
            e = names.setdefault(i, {}).setdefault(l, [])
            if b["p"]["value"].endswith("label"):
                e.insert(0, b["l"]["value"])
            else:
                e.append(b["l"]["value"])
        time.sleep(1)
    json.dump({"root": root, "kind": kind, "items": {i: {"links": links[i], "names": n} for i, n in names.items()}},
              open(path, "w"), ensure_ascii=False)
    print(root, kind, len(q), len(names), flush=True)
    time.sleep(1)
