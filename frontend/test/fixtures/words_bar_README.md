# The bar for the word layer

`words_bar_tune.jsonl` and `words_bar_holdout.jsonl`: real words for things in
en, de, fr, es and nl, with the categories and pictures that would be right.
Tune on the first; the second is only ever read as totals, for a finished
model. Nothing here may be used to train (`intelligence/words`).

Built by `intelligence/words/bar/`. Where the words are from:

- Recipe ingredient lines of this repo's own recipe fixtures.
- Till lines from Open Prices receipts, https://prices.openfoodfacts.org,
  CC BY-SA 4.0.
- Names from the Open Food Facts, Open Beauty Facts and Open Products Facts
  taxonomies, https://world.openfoodfacts.org, Open Database License 1.0. These
  two files, as a database derived from them, are offered under the same
  licence.
- Chores and interface words of this app, as lines that are nothing to buy.

They are test data and are not part of the app.
