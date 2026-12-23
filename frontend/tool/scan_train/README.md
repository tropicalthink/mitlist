# Training the scanner's reader

A kit for one rented Linux machine with an NVIDIA card. It takes the published
PP-OCRv6 small reader (Apache 2.0), keeps the 539 characters the app reads, and
teaches it handwriting and shopping words. The app is not needed there, and
nothing of ours goes there: no photos of ours, no keys, no names.

```bash
./pack.sh /tmp/kit.tar.gz            # here: this folder, plus the public tune answers
# on the machine:
tar xzf kit.tar.gz && cd kit
./train.sh /workspace/run            # the same line again picks up where it stopped
# copy back /workspace/run/result.tar.gz (reader.onnx, reader.int8.onnx, log)
```

`./train.sh WORK --tiny` runs every step on 400 drawn lines on the processor.

## What it trains on

| Lines | How many | Licence |
|---|---|---|
| GNHK, training split (English, phone photos) | about 9,000 | CC BY 4.0 |
| ScaDS.AI German, without the 38 writers the bar measures | about 5,200 | CC BY 4.0 |
| Drawn: list words and receipt rows in en, de, fr, es, nl | 300,000 | made here, fonts OFL and Apache |
| Optional: Open Prices receipts labelled by PaddleOCR-VL 1.8 | what passes | CC BY-SA 4.0, see below |

There is no real French, Spanish or Dutch handwriting with a free licence, so a
gain in those languages cannot be shown, only hoped for.

## The optional receipts

`--with-receipts` is off by default, because two things need a person's yes: the
photos are share-alike (CC BY-SA), and people photograph their own receipts, so
one can show a name. Lines that look private are dropped, which is not a promise.
PaddleOCR-VL 1.8 writes the lines; `receipts.py` first checks it against receipts
whose answers were written by eye and refuses to go on below 98% of prices or 90%
of names. After that a photo counts only when its lines add up to its total. Set
`SECOND_LOOK=http://127.0.0.1:8000` with `flide serve --model
davanstrien/ocr-decision-0.8b --port 8000` running to drop pages with invented
text or loops as well; its limit is set on the same trusted receipts.
`RECEIPT_COUNT` (3000) says how many photos to look at, one request a second.

## Judging the result

The numbers in the log are for lines of the same kind as the training lines. What
counts is the bar (`test/fixtures/scan_bar/README.md`), measured here: put
`reader.onnx` through `tool/compact_ocr_models.py convert`, run `read.dart` and
`score.dart` on tune, and on holdout once, at the end. It ships only if receipts
do not get worse while handwriting gets better.
