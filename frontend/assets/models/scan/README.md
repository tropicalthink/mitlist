# The one scanner's models

6.4 MB in all, the same files on phones and in browsers:

| File | What it does | From |
|---|---|---|
| `detector.onnx` | finds the lines of a receipt or recipe | PP-OCRv6 tiny detector |
| `list_detector.onnx` | finds the lines of a handwritten list | PP-OCRv6 small detector |
| `recognizer.onnx` | reads one line, letter by letter | PP-OCRv6 small recogniser |
| `characters.json` | the letters it knows (Latin script) | |

`tool/make_scan_models.py` makes them: only the Latin letters are kept and each
weight is one byte. Bump `_filesVersion` in
`lib/services/scan/web/scan_worker.dart` with any change here. Used when the
switch in `lib/config/scan_config.dart` is on.

## Licences

PP-OCRv6 is by PaddlePaddle, [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0),
changed as described above. Nothing else is in them: training the recogniser
further on freely licensed handwriting was tried (`tool/scan_train/`) and did not
pay.
