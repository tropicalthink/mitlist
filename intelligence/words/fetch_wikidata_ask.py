"""One question at a time to Wikidata's query service."""
import json, time, urllib.parse, urllib.request

UA = "word-list-builder/1.0 (python-urllib)"


def ask(query, tries=4):
    data = urllib.parse.urlencode({"query": query, "format": "json"}).encode()
    for t in range(tries):
        try:
            req = urllib.request.Request("https://query.wikidata.org/sparql", data=data, headers={
                "User-Agent": UA, "Accept": "application/sparql-results+json"})
            with urllib.request.urlopen(req, timeout=90) as r:
                return json.load(r)["results"]["bindings"]
        except Exception as e:
            print("  retry", t, str(e)[:120], flush=True)
            time.sleep(5 * (t + 1) ** 2)
    return None
