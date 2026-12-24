# ONNX Runtime Web

`dart run tool/fetch_scan_runtime.dart` puts three files of onnxruntime-web 1.31.1
here (not committed, 15 MB; 3.8 MB compressed). A browser fetches them the first
time someone scans, never before, and keeps them. To scan with
`flutter run -d chrome`, also compile the worker:
`dart compile js -O4 web/scan_worker.dart -o web/scan_worker.dart.js`.

A runtime built with only the operators our three graphs use would be smaller
(about 15 operators; a guess is 2 to 3 MB instead of 14.8 MB) and quicker to
compile, which alone takes 200 to 290 MB of memory in WebKit. Not done and not
measured: it would be a build of our own to look after.

Copyright (c) Microsoft Corporation. MIT License:
https://github.com/microsoft/onnxruntime/blob/main/LICENSE
