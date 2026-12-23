# Training the scanner's reader

Takes the published PP-OCRv6 small reader (Apache 2.0) with the letters the app
reads and teaches it handwriting. The app ships the average of a trained and the
published reader, see the end. Nothing of ours goes in: no photos, no names of
people, no lists.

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
- **None of three short runs paid** (2026-12-23: 0.9, 1.2 and 0.9 hours, the last
  one with `--anchor`, which also holds it to the published reader's answers on
  till lines). The kept-back handwriting got better every time (words from photos
  exact 35% to 44%, German lines 4% to 9%). The bar did not: items right on the
  43 tune lists 272 of 393 published, 274 after the first run, 254 after half an
  hour with the anchor, while receipts fell from 92.9% of lines to 91.1% and
  90.9%, though the drawn till lines in the log had got *better*.
- **An average of the two did** (`blend.py`, 60% of a short run's weights and 40% of
  the published ones), once the decoder could build phrases from single words
  (`words.py`). Tune lists, new household / months: published 290 / 985, average
  301 / 1,013, the trained one alone 296 / 1,005 (at nearly the same settings); receipts keep 93.2% of lines.
  Before that the better letters bought nothing.
- So trust the bar, not the log: lists with `tool/scan_bar/items.dart`, receipts
  with `read.dart` and `score.dart`. What seems to be missing is real, free
  photos of handwritten lists and of print to train on.
