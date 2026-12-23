# The bar the scanner is measured on

`lists.json`, `receipts.json` and `handwriting.json` name the photos, hold the answers and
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
| Handwritten shopping lists from Openverse, `lists.json` | 61 photos: tune 43 (393 items), holdout 18 (211 items) | mixed | each photo's own licence, in the file | testing only |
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

Lists run through `tool/scan_bar/items.dart`, recipes through
`tool/scan_bar/recipes.dart` (answers in `recipes.json`, photos in `samples/recipes/`),
and both through a browser with `tool/scan_bar/web.py`.

**What is an item, and when is its name right** (decided 2026-12-23, the same for every
scanner and photo set; `--key old` scores as before):

- A shop's name over its part of the list, a title, a date and a person's name are not
  items: neither missed when left out nor counted when read (`!` in `lists.json`,
  `"heading"` in the manifests of `samples/`).
- A word misspelt on the paper is right as it is written and as it is meant (`¦`,
  `"meant"`: "cibatta", ciabatta).
- Another spelling or number of the same thing is right when the app files both under
  one thing (chili and chilli, Tomate and Tomaten). Another thing is wrong, however close.

An item is **right** when its name, amount and unit are; **sure but wrong** when the
review would show it as settled (0.85 for the one scanner, 0.7 for today's);
**extra** when nobody wrote it. A **new** household has bought nothing. The one with
**months** behind it knows each item of the list with a chance of 75%, plus things
that are not on it; its numbers are three draws per photo, so three times the count.

## Results, 2026-12-23

**Today**: the phone scanner in the app (43.4 MB). **New**: the one scanner behind
`MITLIST_ONE_SCANNER` (6.4 MB). Published PP-OCRv6 weights, no training of ours.

Handwritten lists, holdout, 18 photos:

| | today | new | new in Chromium |
|---|---|---|---|
| Right, new household (211) | 107 (50.7%) | **136 (64.5%)** | 134 (63.5%) |
| Right, months (633) | 355 (56.1%) | 467 (73.8%) | **469 (74.1%)** |
| Sure but wrong, new / months | 47 / 99 | 8 / 10 | 9 / 7 |
| Extra, new (of them sure) | 13 (8) | 16 (2) | 16 (0) |
| Extra, months (sure) | 39 (24) | 41 (4) | 40 (5) |
| Words no list knows, as written (74) | 31 | 33 | 33 |

Tune, 43 photos: today 54.2% / 61.4%, new 69.2% / 80.0%.

Since then, on tune only (the holdout has not been read again):

| 43 photos, 393 items | right, new household | right, months | sure but wrong | extra, sure |
|---|---|---|---|---|
| the version above | 272 (69.2%) | 943 (80.0%) | 15 / 23 | 6 / 19 |
| rows, second looks, single words, averaged reader | 301 (76.6%) | 1,013 (85.9%) | 7 / 14 | 2 / 6 |

Choosing the reader and the weights on four fifths of the photos and scoring the rest
(5-fold, whole photos, 200 draws) gives 76.5% and 85.8%, so the choice of settings flatters
the numbers little. The rules themselves were written looking at these photos, which no
cross-validation can undo: only fresh photos can say. Drawing the 43 photos anew
(bootstrap) puts 95% of the results between 70 and 83%, and 80 and 90%.

Receipts, holdout, 110 photos:

| | today | new | new in Chromium |
|---|---|---|---|
| Lines right (1,005) | 80.6% | 88.6% | **88.7%** |
| Prices | 92.1% | 93.2% | **93.4%** |
| Names to the letter | 71.1% | 75.6% | **76.0%** |
| Totals (77) | **70** | 67 | 67 |
| Stores (103) | **70** | 67 | 67 |
| Dates (59) | 53 | **55** | 55 |
| Deposits (24) | **24** | 23 | 23 |
| Discounts (82) | 65 | **67** | 67 |
| Whole receipts (75) | 47 | **50** | 50 |
| No line too many (75) | **67** | 65 | 65 |
| "Adds up" and is right | 48/49 | **51/51** | 51/51 |

On the tune half the new one gets 92.9%: expect the holdout's number, not that one.

Recipes (4 photos, tuned on them): today 28 of 30 ingredients found, 24 exact, 3 of 4
titles; new 26 found, 22 exact, 4 of 4 titles.

Handwriting, single lines cut out by hand, holdout (GNHK 985 English lines, ScaDS 313 German):

| | GNHK exact | GNHK letters wrong | ScaDS exact | ScaDS letters wrong | Size |
|---|---|---|---|---|---|
| Old reader | **37.5%** | 18.4% | 4.2% | 35.6% | 38.4 MB |
| New reader | 28.5% | **16.0%** | 3.2% | 26.4% | 6.2 MB |
| `naeyn/de-htr-web-v2` | 5.6% | 35.7% | **14.7%** | **8.9%** | 10 MB |

(Read before the reader's weights were made one byte each.)

Time per photo on a busy laptop: a list 0.9 s read and 0.1 s decided, 4.5 s in
Chromium; a receipt 2.0 s, today 9.1 s, 5.5 s in Chromium.

The holdout's receipts were scored three times this day and its lists twice: for the
first version (receipts only), right before and right after the grocery catalogue was
replaced by the word list. Its mistakes were never looked at.

**Not proven:** a real phone, Safari, and handwriting in French, Spanish and Dutch.

## The check: taps until the list is right

`tool/scan_bar/check.dart` on what the scanner says of the 43 tune photos (`tool/scan_bar/lines.dart`),
counting a tap for each press and a letter for each key, the add included. A missed line is counted
as typed, though the check reads most of them when they are tapped on the photo.

| | taps, old form | taps, the check | letters, old form | letters, the check |
|---|---|---|---|---|
| A photo, new household | 9.4 | **6.1** | 27.9 | **16.5** |
| A photo, months of history | 6.9 | **4.1** | 11.6 | **4.9** |
| Nothing read wrong | 2.7 | **1.0** | 0 | 0 |
| A wrong word | 2.5 | **1.9** | 19.5 | **10.2** |
| No item at all (a stray mark, print) | 1.0 | **0.5** | 0 | 0 |
| A heading or a note | 1.0 | **0.6** | 0 | 0 |
| A missed line | 2.0 | 2.0 | 8.6 | 8.6 |
| Another item | 2.8 | **1.9** | 11.9 | **6.5** |
| One item read as two | 2.7 | **1.8** | 19.5 | **9.5** |
| Two items read as one | **2.0** | 3.0 | 9.5 | 9.5 |
