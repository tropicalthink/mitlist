# On-device OCR evaluation

The scanner is measured on `scan_bar/README.md`'s photos. This is the older run on a
connected phone, over the app's own code; its baselines (`OCR_BASELINE_*`,
`OCR_HANDWRITING_BAKEOFF.md`) are of scanners that are gone.

The committed manifest contains transcriptions and line status only. Sample
photos remain outside the repository and are never included in production app
assets.

From `frontend/`, prepare the private device payload:

```bash
dart run tool/prepare_ocr_eval.dart /home/whtvrboo/Downloads/samples
```

The preparation step generates an ignored Dart test target containing the
private bytes. This avoids command-line size limits while ensuring the photos
are compiled only into the evaluation build, never the production app.

Connect an Android or iOS device, then record and score the current baseline:

```bash
dart run tool/run_ocr_eval.dart DEVICE_ID
```

Score the resulting raw OCR output:

```bash
dart run tool/score_ocr_eval.dart \
  test/fixtures/ocr_eval_manifest.json \
  build/ocr_eval_results_ppocrv6_device.json
```

The device test sends each original capture through the production portable
PP-OCRv6 path. The app does not use OpenCV or a platform OCR API. The report
includes normalized character and word error rates, readable-line recall,
exact-line rate, crossed-out detection recall, unmatched predictions, and mean
OCR latency. Illegible regions do not affect transcript accuracy.
Without region bounding boxes, unmatched predictions are a conservative
hallucination signal rather than a definitive illegible-region score.

The first Android result is recorded in `OCR_BASELINE_MLKIT_ANDROID.md`.
The first production PP-OCRv6 host result is recorded in
`OCR_BASELINE_PPOCRV6_HOST.md`.

The opt-in correction collector, writer-disjoint dataset builder, fine-tuning
instructions, and model-promotion gates are documented in `OCR_TRAINING.md`.
