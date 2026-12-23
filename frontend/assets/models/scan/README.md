# The one scanner's models

6.5 MB in all, the same files on phones and in browsers:

| File | What it does | From |
|---|---|---|
| `detector.onnx` | finds the lines of a receipt or recipe | PP-OCRv6 tiny detector |
| `list_detector.onnx` | finds the lines of a handwritten list | PP-OCRv6 small detector |
| `recognizer.onnx` | reads one line, letter by letter | PP-OCRv6 small recogniser, trained further on handwriting |
| `characters.json` | the letters it knows (Latin script) | |

`tool/make_scan_models.py` makes them: only the Latin letters are kept and each
weight is one byte. Bump `_filesVersion` in
`lib/services/scan/web/scan_worker.dart` with any change here. Used when the
switch in `lib/config/scan_config.dart` is on.

## Licences

PP-OCRv6 is by PaddlePaddle, [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0),
changed as described above. The recogniser was trained further
(`tool/scan_train/`) on

- GNHK, the GoodNotes Handwriting Kollection, training split (CC BY 4.0);
- the ScaDS.AI German handwriting dataset (CC BY 4.0);
- handwritten cross-outs by Wahlin and others (CC BY 4.0);
- AIDA handwritten lines from Finnish business archives (MIT);
- lines drawn with fonts under the SIL Open Font License or Apache 2.0.

None of the pictures is in the app.
