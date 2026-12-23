# The bar for the word layer

`words_bar_tune.jsonl`, `words_bar_holdout.jsonl` and `words_bar_fresh.jsonl`:
real words for things in en, de, fr, es and nl, with the categories and pictures
that would be right. Tune on the first; the other two are only ever read as
totals. The holdout's totals were seen while the first models were chosen, so
the fresh one (a new sample from the same sources, December 2026) was drawn
afterwards. It was read twice: at a sureness of 0.95 it showed 8 of 303 lines that
are nothing to buy with a wrong category where the old catalogue had 5, so the
sureness went up to 0.98, chosen on the other two (the lowest with room to
spare at which nothing there was worse than the old catalogue). Nothing here may be used to
train (`intelligence/words`).

A thing nobody puts on a shopping list ("paper folding machine") may fairly be
filed under any category its taxonomy branch belongs to: that is a rule per
branch (`fair`, in `intelligence/words/bar/assemble.py`), not a choice per row.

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
