"""Ordinary words of the five languages, from Wikidata's lexemes (CC0): what a
line may say that is nothing to buy. python -I lexemes.py OUT_DIR"""
import json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fetch_wikidata_ask import ask
out = sys.argv[1]
for lang, q in dict(en="Q1860", de="Q188", fr="Q150", es="Q1321", nl="Q7411").items():
    for kind, c in dict(verb="Q24905", adjective="Q34698", noun="Q1084").items():
        path = f"{out}/lex_{lang}_{kind}.json"
        if os.path.exists(path):
            continue
        rows = ask(f"SELECT DISTINCT ?w WHERE {{ ?l dct:language wd:{q}; wikibase:lexicalCategory wd:{c}; wikibase:lemma ?w }} LIMIT 9000")
        json.dump([r["w"]["value"] for r in rows or []], open(path, "w"), ensure_ascii=False)
        print(lang, kind, len(rows or []), flush=True)
        time.sleep(2)
