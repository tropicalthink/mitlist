#!/bin/sh
# Leaves a gzip -9 copy beside every compressible file of a Flutter web
# build, for nginx's gzip_static (default.conf.template). A cold start
# downloads main.dart.js, CanvasKit and the fonts before the first frame;
# compressing them once at build time costs no CPU per request.
# Usage: precompress.sh <build/web>
set -eu
find "$1" -type f -size +1k \( -name '*.js' -o -name '*.mjs' -o -name '*.wasm' \
  -o -name '*.json' -o -name '*.ttf' -o -name '*.otf' -o -name '*.html' \
  -o -name '*.css' -o -name '*.svg' -o -name '*.txt' -o -name 'NOTICES' \) \
  -exec gzip -9 -k -f {} +
