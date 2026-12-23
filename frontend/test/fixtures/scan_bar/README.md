# The bar the scanner is measured on

`receipts.json` and `handwriting.json` name the photos, hold the answers and
split them into **tune** and **holdout**. The photos themselves stay out of the
repository (`~/.cache/mitlist-ocr`, or `MITLIST_OCR_CACHE`):

```bash
python -I tool/scan_bar/fetch.py receipts       # one request a second
python -I tool/scan_bar/fetch.py handwriting
```

Tune on tune. Nobody looks at the holdout's mistakes, only at its totals:
`score.dart --show` refuses to list them.

## What is in it

| Set | Size | Languages | Licence | Use |
|---|---|---|---|---|
| Receipt photos from [Open Prices](https://prices.openfoodfacts.org) | 219 receipts, 2,300 lines | fr 42, de 42 (2 from Austria), es 38, nl 42 (7 from Flanders), en 55 (27 UK, 28 US) | CC BY-SA 4.0, © Open Prices / Open Food Facts contributors | testing only, never training |
| [GNHK](https://github.com/GoodNotes/GNHK-dataset), official test split | 172 phone photos of handwritten pages | en | CC BY 4.0, Lee, Chung and Lee, ICDAR 2021 | testing (its training split may be trained on) |
| [ScaDS.AI German handwriting](https://doi.org/10.5281/zenodo.18301532) | 38 writers, 601 lines, the writers `naeyn/de-htr-web` never trained on | de | CC BY 4.0, Burghardt and Alzin | testing (its other 737 pages may be trained on) |
| Our own lists, `samples/` | 14 Commons photos and 6 private ones | mostly de and en | see `samples/commons/ATTRIBUTION.md` | testing only |

**There is no real handwriting test data for French, Spanish or Dutch.** Two
single photos (one Spanish, one Dutch list, both from Commons) are all there is;
RIMES, IAM and CVL are non-commercial and are not used. Whatever is said about
handwriting in those languages is unproven.

## The receipts

One entry per photo; its page on the source is
`https://prices.openfoodfacts.org/proofs/<id>`. Written by eye from the photos by
an AI assistant (Claude) and checked by addition: on every receipt marked
`complete` the lines add up to the total to the cent. A person should still spot
check them. The answers are as printed, under the same CC BY-SA 4.0 as the photos.

- `lines`: `[name, cents, flags]`. Flags: `d` discount, `p` deposit paid or
  returned, `t` tax added at the till (US), `w` sold by weight. Names leave out
  the count, the article number and the tax letter.
- `total` is what was finally paid. `store`, `date` and `total` are null when the
  photo does not show them. `complete` is false when lines are cut off or covered.
- `quality`: A clean, B creased, tilted, faded or shaded, C hard to read for a
  person too.
- Halves share no contributor, so no person's paper, phone or habits are in both.
- Nothing personal is written down: no names, card digits or signatures.
- One photo of the 220 picked was dropped: an app had redrawn it.

## Measuring

```bash
export MITLIST_ORT_LIB=/path/to/libonnxruntime.so   # 1.20 or newer
dart run tool/scan_bar/read.dart --det DET.onnx --rec REC.onnx \
  --chars CHARS.json --kind document \
  --images ~/.cache/mitlist-ocr/receipts/bar.txt --out run.json
dart run tool/scan_bar/score.dart receipts run.json --split tune --by language --show
```

`read.dart` runs the app's own `ScanEngine`, and `score.dart` the app's own
`ReceiptParser`. A line counts as right when its price is right to the cent and
its name is at least 80% right, letter by letter, accents and case aside.

Lists run through `tool/scan_bar/lists.dart`, recipes through
`tool/scan_bar/recipes.dart` (answers in `recipes.json`, photos in `samples/recipes/`).

## Results, 2026-12-23

**Old**: today's phone scanner (43.4 MB). **New**: the one scanner behind
`MITLIST_ONE_SCANNER` (7.2 MB). Both use today's `ReceiptParser`; **before** is the
old scanner with the parser as it was when this bar was made.

Receipts, holdout, 110 photos, scored once with everything frozen:

| | before | old | new | new in Chromium |
|---|---|---|---|---|
| Lines right (1,005) | 61.4% | 80.6% | **88.5%** | 87.1% |
| Prices | 78.5% | 92.1% | **93.5%** | 92.1% |
| Names to the letter | 46.9% | 71.1% | **76.3%** | 74.7% |
| Totals (77) | 49 | **70** | 68 | 67 |
| Stores (103) | 56 | **70** | 66 | 65 |
| Dates (59) | 47 | 53 | **55** | 54 |
| Whole receipts (75) | 22 | 47 | **49** | 49 |
| "Adds up" and is right | 24/25 | 48/49 | **50/50** | 50/50 |

Lines right by language, old / new: fr 80.2 / 91.2, de 82.9 / 92.7, es 81.3 / 83.9,
nl 78.3 / 88.9, en 81.3 / 85.0. By quality: A 92.3 / 92.8, B 77.1 / 91.7, C 61.8 / 68.2.
On the tune half the new one gets 92.3%: expect the holdout's number, not that one.

Handwriting, single lines cut out by hand, holdout (GNHK 985 English lines, ScaDS 313 German):

| | GNHK exact | GNHK letters wrong | ScaDS exact | ScaDS letters wrong | Size |
|---|---|---|---|---|---|
| Old reader | **37.5%** | 18.4% | 4.2% | 35.6% | 38.4 MB |
| New reader | 28.5% | **16.0%** | 3.2% | 26.4% | 6.2 MB |
| `naeyn/de-htr-web-v2` | 5.6% | 35.7% | **14.7%** | **8.9%** | 10 MB |

Our own lists (not split; both readers were chosen with them in sight), lines exact,
with a new household / with every item known:

| | Commons (140) | our 6 (45) | Lines found | Crossed out found |
|---|---|---|---|---|
| Old | 47 / 80 | 23 / 32 | 111, 44 | 5 of 10, 5 of 6 |
| New | 46 / 82 | 22 / 31 | 106, 40 | 2 of 10, 4 of 6 |
| New reader, old line finder (11.2 MB) | 50 / 83 | 22 / 32 | 112, 40 | 5 of 10, 3 of 6 |

The old line finder costs the new reader receipts (tune: 89.5% of lines against
92.3%), so the best next step is one finder for lists and one for receipts.

Recipes (4 photos, tuned on them): 28 of 30 ingredients found by both, 25 exact
against 24.

Indra tiny (Apache 2.0) on the tune receipts with our parser of that day: 72.1% of
lines, 82.0% of prices, 46.6% whole receipts; the fastest (0.5 s) and the least
memory (315 MB).

Time and memory were taken on a busy laptop, so they compare only roughly: a
receipt takes the new scanner about 3 s and the old about 10 s; peak memory 839 MB
against 1,275 MB. In Chromium a receipt takes 7.7 s (median), in Firefox 11 s
(20 tune photos, same accuracy as native).

**Not proven:** a real phone, Safari, and handwriting in French, Spanish and Dutch.
