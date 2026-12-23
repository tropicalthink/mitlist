# Training the scanner's reader

Takes the published PP-OCRv6 small reader (Apache 2.0) with the letters the app
reads and teaches it handwriting. The app ships the average of a trained and the
published reader, see the end. Nothing of ours goes in: no photos, no names of
people, no lists.

## On a rented card, in one go

```bash
./kit.sh NAMES.json kit.tar.gz          # here: names.json is the app's word list
tar xzf kit.tar.gz && kit/run.sh /work  # there, in tmux; ends after 8 hours at the latest
```

`run.sh` installs, trains a minute on drawn lines and writes an ONNX file (so a
bad machine shows in minutes, `DRY=1` stops there), packs the data beside the
training, trains the variants one after another and leaves `/work/result.tar`:
float ONNX files, each training's log and the scores. Run it again after a stop
and it goes on. Every download is pinned in `data.txt`. It needs Python 3.11 and
a CUDA 12.6 driver, 40 GB of disk, 24 GB of memory and 10 cores or more: the
processor draws the lines, and `waited` in the log says how much of the time the
card stood waiting for them.

## By hand

```bash
python -I fetch.py WORK                      # everything of data.txt and fonts.txt
python -I pack.py WORK && python hands.py WORK
python train.py WORK NAME --hours 4          # the same line again goes on
python finish.py WORK OUT NAME               # or export.py for one file
cd ../.. && python tool/make_scan_models.py assets/models/scan --recognizer reader.onnx
```

`WORK/names.json` holds the names of the app's word list. On a GTX 10xx: a cu126
build of PyTorch, and `PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True`.

## What it trains on

| Lines | Licence |
|---|---|
| [GNHK](https://github.com/GoodNotes/GNHK-dataset), the authors' training split: phone photos | CC BY 4.0 |
| [ScaDS.AI German handwriting](https://doi.org/10.5281/zenodo.18301532), without the 38 writers the bar measures (`measured_writers.json`) | CC BY 4.0 |
| `Shree10/SSL-HWD-Words`, the labelled part: words of 835 writers, notes and letters in English | Apache 2.0 |
| `fhswf/german_handwriting`: notes of 15 people | AFL 3.0 |
| `caveman273/aida-handwritten`: letters from Finnish business archives | MIT |
| `wahlinski/handwritten_cross-outs`: words, some crossed out | CC BY 4.0 |
| Drawn list lines, amounts and till lines | made here, fonts OFL and Apache |

The reader in the app now comes from GNHK, ScaDS.AI and drawn lines alone; the
others are for the next one. Not used: RIMES, IAM and CVL (non-commercial), Open
Prices photos (share-alike) and the photographed lists of the bar.

Lines are drawn afresh for every batch (`lines.py`): one to three words of one
hand side by side (`joined`), phrases cut from photos, whole lines, words on a
drawn page, list lines and amounts in handwriting fonts, till lines. Every
writer is as likely as any other, however much they wrote.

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
- The reader in the app is that average with a run of 4,200 steps made elsewhere
  (2026-12-23). From its log: drawn handwriting is learnt almost at once (97%), so
  little of it is enough; phrases cut from the same few hundred GNHK pages were
  learnt by heart, so writers count, not rows; drawn till lines slipped from 100%
  to 98.4% late, so a longer run holds harder to print (`--anchor 3`).
- SSL-HWD's labels are good: the published reader is sure of something else in one
  word of a thousand. Its words are half function words, so `hands.py` takes at
  most three of a kind and 1,500 words of a writer: about 470,000 of 2.1 million.
- So trust the bar, not the log: lists with `tool/scan_bar/items.dart`, receipts
  with `read.dart` and `score.dart`. What seems to be missing is real, free
  photos of handwritten lists and of print to train on.
