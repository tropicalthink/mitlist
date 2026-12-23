# Training the scanner's reader

Takes the published PP-OCRv6 small reader (Apache 2.0) with the letters the app
reads and teaches it handwriting, without letting it forget print. Nothing of
ours goes in: no photos, no names of people, no lists.

```bash
python -I pack.py WORK                       # the handwriting, from WORK/raw
python train.py WORK NAME --hours 4          # the same line again goes on
python export.py WORK WORK/runs/NAME/best.pt reader.onnx
cd ../.. && python tool/make_scan_models.py assets/models/scan --recognizer reader.onnx
```

`WORK/raw` holds the downloads below, `WORK/fonts/{hand,till}` the fonts of
`fonts.txt`, `WORK/names.json` the names of the app's word list. Needs PyTorch
(on a GTX 10xx: a cu126 build), transformers, safetensors, pyarrow and Pillow.
Set `PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True` on a small card.

## What it trains on

| Lines | Licence |
|---|---|
| [GNHK](https://github.com/GoodNotes/GNHK-dataset), the authors' training split: phone photos | CC BY 4.0 |
| [ScaDS.AI German handwriting](https://doi.org/10.5281/zenodo.18301532), without the 38 writers the bar measures (`measured_writers.json`) | CC BY 4.0 |
| `caveman273/aida-handwritten`: letters from Finnish business archives | MIT |
| `wahlinski/handwritten_cross-outs`: words, some crossed out | CC BY 4.0 |
| Drawn list lines and till lines | made here, fonts OFL and Apache |

Not used: RIMES, IAM and CVL (non-commercial), Open Prices photos (share-alike)
and the photographed lists of the bar.

## What was learnt on the way

- A GTX 1060 (3 GB) does 45 to 55 lines a second in 1.7 GB, so an hour is about
  180,000 lines. Keep every batch to shapes the card has seen: each new one costs
  it most of a second.
- BatchNorm stays as published: batches this small cannot measure their own.
- `--anchor`: on till lines the reader is also held to what the published one
  answers. Without it an hour of handwriting cost it receipts (tune: 92.9% of
  lines down to 91.1%, 76 of 81 totals down to 67), though the drawn till lines
  in the log had got *better*: trust the bar, not the log.
- The log's numbers are for lines like the training lines. What counts is the
  bar (`test/fixtures/scan_bar/README.md`): lists with `items.dart`, receipts with
  `read.dart` and `score.dart`.
