#!/usr/bin/env bash
# Builds the site's two web fonts from the app's font files: Inter (reading,
# weights 400-600, text optical size) and Space Grotesk (titles, 500-700),
# subset to Latin for en/de/es/fr/nl plus the euro sign and typographic
# punctuation. Needs Python fontTools with brotli (apt: python3-fonttools python3-brotli).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
fonts=$here/../../frontend/assets/fonts
out=$here/../public/fonts
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$out"
unicodes="U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+2000-206F,U+20AC,U+2122,U+2190-2193,U+2212,U+FEFF,U+FFFD"
python3 -m fontTools.varLib.instancer -q -o "$tmp/inter.ttf" "$fonts/InterVariable.ttf" wght=400:600 opsz=14
python3 -m fontTools.varLib.instancer -q -o "$tmp/grotesk.ttf" "$fonts/SpaceGrotesk.ttf" wght=500:700
for f in inter grotesk; do
  python3 -m fontTools.subset "$tmp/$f.ttf" --unicodes="$unicodes" --layout-features='kern,liga,calt,tnum,case,ccmp,locl,mark,mkmk' \
    --flavor=woff2 --no-hinting --desubroutinize --output-file="$out/$f.woff2"
done
ls -l "$out"
