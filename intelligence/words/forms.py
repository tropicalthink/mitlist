"""The other number of the words in the names ("tomatoes" of "tomato"), from
Wikidata's lexemes (CC0), for test/words/typing_test.dart: people type either.

python -I forms.py CACHE.json FRONTEND_DIR   (asks only for words not in the cache)"""
import json, os, re, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import things
from fetch_wikidata_ask import ask

cache, app = sys.argv[1:]
LANG = dict(en="Q1860", de="Q188", fr="Q150", es="Q1321", nl="Q7411")
known = json.load(open(cache)) if os.path.exists(cache) else {l: {} for l in LANG}
ts = [t for t in things.load() if not t["kept"]]
rows = []
for l in things.LANGS:
    words = sorted({w.lower() for t in ts for n in t["names"][l] for w in re.split(r"[^\w]+", n) if len(w) > 2})
    asked = known[l].setdefault("", [])
    new = [w for w in words if w not in set(asked)]
    for k in range(0, len(new), 150):
        some = [w.capitalize() if l == "de" else w for w in new[k:k + 150]]
        v = " ".join(json.dumps(w, ensure_ascii=False) + "@" + l for w in some)
        kinds = "wd:Q1084" if l == "de" else "wd:Q1084 wd:Q34698"  # nouns, adjectives
        found = ask(f"""SELECT DISTINCT ?r ?o ?n ?nom WHERE {{ VALUES ?r {{ {v} }} VALUES ?c {{ {kinds} }}
 VALUES ?n {{ wd:Q110786 wd:Q146786 }} ?f ontolex:representation ?r . ?l ontolex:lexicalForm ?f ;
 dct:language wd:{LANG[l]} ; wikibase:lexicalCategory ?c ; ontolex:lexicalForm ?g .
 ?g ontolex:representation ?o ; wikibase:grammaticalFeature ?n .
 BIND(EXISTS {{ ?g wikibase:grammaticalFeature wd:Q131105 }} AS ?nom) }}""")
        if found is None:
            sys.exit("no answer")
        for r in found:
            if l != "de" or r["nom"]["value"] == "true":
                got = known[l].setdefault(r["r"]["value"].lower(), [])
                form = [r["o"]["value"].lower(), "p" if r["n"]["value"].endswith("Q146786") else "s"]
                if form not in got:
                    got.append(form)
        asked += new[k:k + 150]
        time.sleep(1)
    other = {}
    for w, forms in known[l].items():
        if not w:
            continue
        mine = {n for o, n in forms if o == w}
        if len(mine) != 1:
            continue  # one word for both, or neither
        a = things.fold(w)

        def far(o):
            b = things.fold(o)
            same = len(os.path.commonprefix([a, b]))
            # (Not the little one, nor the other gender.)
            return (b.endswith(("je", "jes")) and not a.endswith(("je", "jes")),
                    b.endswith("as") and not a.endswith(("a", "as")), -same, len(b), b)
        rest = sorted({o for o, n in forms if n not in mine and o != w}, key=far)
        if rest and not far(rest[0])[0] and things.fold(rest[0]) != a:
            other[w] = rest[0]
    for w in words:
        o = other.get(w)
        if o is None and l in ("de", "nl"):  # "kidneybohnen" by its last part
            for i in range(2, len(w) - 3):
                if w[i:] in other:
                    o = w[:i] + other[w[i:]]
                    break
        if o:
            rows.append(f"{l}\t{things.fold(w)}\t{things.fold(o)}")
json.dump(known, open(cache, "w"), ensure_ascii=False)
with open(f"{app}/test/fixtures/word_numbers.tsv", "w") as f:
    f.write("\n".join(dict.fromkeys(rows)) + "\n")
print(len(rows), "words")
