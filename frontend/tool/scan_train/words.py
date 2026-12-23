"""The single words phrases on a list are made of ("lawn", "pakje", "unsalted").

    python -I words.py CORPUS.jsonl OUT.txt [20000]

CORPUS is what intelligence/words/corpus.py writes: the app's own names,
USDA FoodData Central (public domain) and Wikidata labels and lexemes (CC0).
OUT holds one line per weight, the weight and then its words; the decoder
reads a phrase as likely as the words in it. No test photo's answer is read.
"""
import collections, json, math, re, sys, unicodedata

WEIGHT = {"names": 4, "kept": 1.5, "usda": 1, "pictures": 1, "made": 0.5, "to do": 1,
          "wikidata": 0.02, "lex_noun": 0.3}
corpus, out = sys.argv[1:3]
count = int(sys.argv[3]) if len(sys.argv) > 3 else 20000


def fold(text):
    return "".join(c for c in unicodedata.normalize("NFD", text.lower()) if not unicodedata.combining(c))


forms, score = collections.defaultdict(collections.Counter), collections.Counter()
for line in open(corpus, encoding="utf-8"):
    row = json.loads(line)
    weight = WEIGHT.get(row["s"], 0.1)
    if row["s"] == "wikidata" and (not row["c"] or row["c"] == ["none"]):
        continue  # nothing anyone buys: battles, ships and places
    seen = set()
    for word in re.findall(r"[^\W\d_]+(?:'s)?", row["t"]):
        key = fold(word)
        if len(key) < 2 or key in seen:
            continue
        seen.add(key)
        forms[key][word.lower()] += weight
        score[key] += weight

by_weight = collections.defaultdict(list)
for key, value in score.most_common(count):
    # A tenth apart is close enough, and equal weights share a line.
    by_weight[round(1.1 ** round(math.log(value, 1.1)), 2)].append(forms[key].most_common(1)[0][0])
with open(out, "w", encoding="utf-8") as f:
    for weight in sorted(by_weight, reverse=True):
        f.write(f"{weight:g} {' '.join(sorted(by_weight[weight]))}\n")
