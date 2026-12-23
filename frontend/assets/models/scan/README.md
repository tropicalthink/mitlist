# The one scanner's models

6.6 MB in all, the same files on phones and in browsers:

| File | What it does | From |
|---|---|---|
| `detector.onnx` | finds the lines of a receipt or recipe | PP-OCRv6 tiny detector |
| `list_detector.onnx` | finds the lines of a handwritten list | PP-OCRv6 small detector |
| `recognizer.onnx` | reads one line, letter by letter | PP-OCRv6 small recogniser, 60% of the way to one trained further on handwriting |
| `characters.json` | the letters it knows (Latin script) | |
| `words.txt` | 20,000 single words, so a phrase nobody listed ("lawn bags") is read word by word | `tool/scan_train/words.py` |

`tool/make_scan_models.py` makes them: only the Latin letters are kept and each
weight is one byte (`--recognizer` takes the trained reader and averages it). Bump `_filesVersion` in
`lib/services/scan/web/scan_worker.dart` with any change here. Used when the
switch in `lib/config/scan_config.dart` is on.

## Licences

PP-OCRv6 is by PaddlePaddle, [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0),
changed as described above. The recogniser was trained further with
`tool/scan_train/` on the handwriting named in `CREDITS.txt`, which the app
shows with its licences, and on lines drawn by us. The words are from our own names, USDA
FoodData Central (public domain) and Wikidata (CC0).
