"""Which words of the bar the word layer was made from, by name or in training,
for the bar's "unseen" lines, without a look at them:
python met.py TRAINED_WORDS FRONTEND_TEST_DIR"""
import glob, json, sys
from things import fold, load

met = set(open(sys.argv[1], encoding="utf-8").read().split("\n"))
met |= {fold(n) for t in load(log=lambda *_: None) for names in t["names"].values() for n in names}
bar = {fold(json.loads(l)["text"]) for p in glob.glob(f"{sys.argv[2]}/fixtures/words_bar_*.jsonl") for l in open(p, encoding="utf-8")}
with open(f"{sys.argv[2]}/words/trained_words.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(sorted(bar & met)) + "\n")
print(len(bar & met), "of", len(bar), "met")
