# What the app knows about words

`words/` holds the names of things in five languages (`words/names/`) and the
scripts that train the small model which reads a word it has no name for: what
kind of thing it is, or that it is nothing to buy.

```bash
intelligence/words/build.sh          # everything, about 20 minutes on a laptop's processor
intelligence/words/build.sh --names  # after an edit in words/names/: seconds
```

It writes `frontend/assets/words/` (the model and the rarer names) and
`frontend/lib/services/words/word_names.dart` (the everyday names). The app
reads them through `frontend/lib/services/words/`.

Add or correct a thing in `words/names/`: `id|category|en|de|fr|es|nl`, further
names for the same thing after a "/". An id never changes and is never taken
out: households have it in their lists and history
(`frontend/test/fixtures/old_catalog_ids.txt` holds every id ever shipped).

How good it is, and against what: `frontend/test/fixtures/words_bar_README.md`.
Nothing in those files is trained on.

`frontend/assets/grocery/store_aisles.json` (where things are in the shops the
app knows) is edited by hand.
