"""The things the app knows by name, from names/*.txt and what the old catalogue
still has to answer for (names/kept.tsv).

A thing: id, category, names per language (first = shown), rank (how common it
is), kept (only there because households have rows that point at it).
"""
import json, os, re

HERE = os.path.dirname(os.path.abspath(__file__))
LANGS = ["en", "de", "fr", "es", "nl"]
CATEGORIES = ["produce", "dairy", "meat", "fish", "bakery", "frozen", "beverages", "snacks", "pantry", "spreads",
              "international", "health", "personal care", "household", "baby", "pet", "flowers"]

_FOLD = {**dict.fromkeys("äàáâãå", "a"), **dict.fromkeys("öòóôõø", "o"), **dict.fromkeys("üùúû", "u"),
         **dict.fromkeys("éèêë", "e"), **dict.fromkeys("íìîï", "i"), "ñ": "n", "ç": "c", "ß": "ss", "œ": "oe", "æ": "ae"}


def fold(text):
    """The same words as foldItemWords in the app."""
    out = []
    for ch in text.lower():
        ch = _FOLD.get(ch, ch)
        out.append(ch if all("a" <= c <= "z" for c in ch) else " ")
    return " ".join("".join(out).split())


def load(log=print):
    things, order = {}, []

    def add(id, cat, names, kept=False):
        if id in things:  # more names for it
            for l, ns in zip(LANGS, names):
                own = things[id]["names"][l]
                own += [n for n in ns.split("/") if n and n not in own]
            return
        assert cat in CATEGORIES, (id, cat)
        things[id] = dict(id=id, cat=cat, names={l: [n for n in ns.split("/") if n] for l, ns in zip(LANGS, names)},
                          rank=len(order), kept=kept)
        order.append(id)

    for line in open(f"{HERE}/names/everyday.txt", encoding="utf-8"):
        if line.strip() and not line.startswith("#"):
            id, cat, *names = line.rstrip("\n").split("|")
            add(id, cat, names)
    for part in ["fresh", "cupboard", "home", "more", "regional"]:
        cat = None
        for line in open(f"{HERE}/names/{part}.txt", encoding="utf-8"):
            line = line.rstrip("\n")
            if line.startswith("# "):
                cat = line[2:] if line[2:] in CATEGORIES else cat
            elif line:
                id, *names = line.split("|")
                add(id, cat, names)
    kept = f"{HERE}/names/kept.tsv"
    if os.path.exists(kept):
        for line in open(kept, encoding="utf-8"):
            id, cat, *names = line.rstrip("\n").split("\t")
            if id not in things:
                things[id] = dict(id=id, cat=cat, names={l: [n] if n else [] for l, n in zip(LANGS, names)},
                                  rank=len(order), kept=True)
                order.append(id)
    ts = [things[i] for i in order]
    # A name belongs to one thing: the one that shows it, else the commoner.
    for l in LANGS:
        owner = {}
        for shown in (True, False):
            for t in ts:
                if t["kept"]:
                    continue
                for n in t["names"][l][:1] if shown else t["names"][l][1:]:
                    owner.setdefault(fold(n), t["id"])
        for t in ts:
            if not t["kept"]:
                names = t["names"][l]
                t["names"][l] = [n for i, n in enumerate(names) if i == 0 or owner[fold(n)] == t["id"]]
    return ts


if __name__ == "__main__":
    ts = load()
    named = [t for t in ts if not t["kept"]]
    print(len(ts), len(named))
    for l in LANGS:
        seen = {}
        for t in named:
            for n in t["names"][l]:
                f = fold(n)
                if f in seen and seen[f] != t["id"]:
                    print(l, n, seen[f], t["id"], sep="  ")
                seen.setdefault(f, t["id"])
    from collections import Counter
    print(Counter(t["cat"] for t in named))
