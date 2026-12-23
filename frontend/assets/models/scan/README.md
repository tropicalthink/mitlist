# The one scanner's models

PP-OCRv6 tiny (finds the lines) and small (reads them), by PaddlePaddle, Apache
License 2.0, cut to Latin script and stored as float16 by
`tool/make_scan_models.py`, which rebuilds them byte for byte. Get them with
`python tool/fetch_ocr_models.py --one-scanner`; only `characters.json` is
committed. Used when the build sets `MITLIST_ONE_SCANNER`
(`lib/config/scan_config.dart`).
