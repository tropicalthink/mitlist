"""Which words of the bar the model was taught, for its "unseen" lines, without a
look at them: python met.py TRAINED_WORDS FRONTEND_TEST_DIR"""
import glob, json, sys
from things import fold

trained = set(open(sys.argv[1], encoding="utf-8").read().split("\n"))
bar = {fold(json.loads(l)["text"]) for p in glob.glob(f"{sys.argv[2]}/fixtures/words_bar_*.jsonl") for l in open(p, encoding="utf-8")}
with open(f"{sys.argv[2]}/words/trained_words.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(sorted(bar & trained)) + "\n")
print(len(bar & trained), "of", len(bar), "taught")
