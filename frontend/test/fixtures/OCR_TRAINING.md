# Offline handwriting OCR training loop

This workflow improves the bundled recognizer without adding a cloud service,
an LLM, or a platform OCR API. Training happens on a private workstation; the
exported ONNX recognizer still runs entirely on-device through the shared
Flutter runtime.

## 1. Collect corrected lines

In **You**, enable **Improve offline handwriting OCR**. During scan review,
open a line and confirm or correct the item name. Only manually reviewed,
non-crossed-out lines without parsed quantity/price fields are eligible.

The collector stores:

- a cropped JPEG of the handwritten line;
- the corrected transcription and original OCR text;
- a random writer token and OCR engine version.

It does not store the complete list photograph, account ID, household ID,
email address, or list contents outside the crop. Data remains in application
support storage until the user explicitly exports or deletes it. Logging out or
deleting the account removes that account's local corpus.

Use one account per writer. Export a ZIP from each writer through **You**.

## 2. Build a writer-disjoint dataset

Gather exports on the private training workstation, then run:

```bash
python tool/prepare_ocr_training_dataset.py \
  --input /private/exports/writer-a.zip \
  --input /private/exports/writer-b.zip \
  --input /private/exports/writer-c.zip \
  --output /private/mitlist-ocr-dataset
```

The command refuses fewer than 1,000 unique lines and fewer than five writers.
It creates `train.txt`, `val.txt`, copied `images/`, an auditable
`samples.jsonl`, the current recognition dictionary, and
`dataset_report.json`. Validation writers never appear in training. Use
`--allow-small` only to exercise the tooling, never to promote a model.

The photographs of the bar (`scan_bar/README.md`) must not be in either half.

## 3. Train, then measure

`tool/scan_train/README.md` trains the reader further and writes it as an ONNX
file. A set made here is one more source of written lines for it; it is not read
there yet, as nobody has sent an export so far.

A new reader goes into the app only when the bar's lists get better and its
receipts and recipes no worse: `scan_bar/README.md` says how to run it.
