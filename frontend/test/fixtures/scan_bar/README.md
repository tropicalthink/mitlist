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
