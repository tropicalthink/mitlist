#!/bin/sh
# Leaves a gzip -9 copy and a brotli copy beside every compressible file of a
# Flutter web build, for nginx to send (default.conf.template). A first visit
# downloads the app, CanvasKit and the fonts before the first frame;
# compressing them once at build time costs no CPU per request.
# Without the brotli command there are only the gzip copies, which nginx then
# sends to everyone.
# Usage: precompress.sh <build/web>
set -eu
find "$1" -type f -size +1k \( -name '*.js' -o -name '*.mjs' -o -name '*.wasm' \
  -o -name '*.json' -o -name '*.ttf' -o -name '*.otf' -o -name '*.html' \
  -o -name '*.css' -o -name '*.svg' -o -name '*.txt' -o -name 'NOTICES' \) \
  -exec gzip -9 -k -f {} +
if command -v brotli >/dev/null 2>&1; then
  # The types default.conf.template has a .br block for.
  find "$1" -type f -size +1k \( -name '*.js' -o -name '*.mjs' \
    -o -name '*.wasm' -o -name '*.json' -o -name '*.ttf' -o -name '*.otf' \
    -o -name '*.txt' \) -exec brotli -q 11 -w 24 -k -f {} +
fi
