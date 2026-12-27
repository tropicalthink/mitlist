#!/bin/bash
# Rebuilds what the app knows about words, from nothing: the sources, the
# corpus, the model (8 minutes on four cores, no graphics card), and the files
# the app ships (assets/words/, lib/services/words/word_names.dart).
#
#   intelligence/words/build.sh [WORK_DIR]        everything
#   intelligence/words/build.sh --names [WORK_DIR]  names/ changed: export only
#
# Sources and licences: names/ is this repo's own; Wikidata items and lexemes
# are CC0; USDA FoodData Central (SR Legacy, April 2018) is public domain.
# Nothing in frontend/test/fixtures/words_bar_* is ever read here.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); repo=$(cd "$here/../.." && pwd)
only=; [ "${1:-}" = --names ] && { only=1; shift; }
work=${1:-${XDG_CACHE_HOME:-$HOME/.cache}/mitlist-words}
mkdir -p "$work"/{wd,usda/sr,build}
[ -x "$work/venv/bin/python" ] || python3 -m venv "$work/venv"
py="$work/venv/bin/python"
if [ -n "$only" ]; then  # (torch is a gigabyte, and only trains)
  "$py" -c 'import numpy' 2>/dev/null || "$work/venv/bin/pip" install -q numpy
else
  "$py" -c 'import torch, numpy' 2>/dev/null ||
    "$work/venv/bin/pip" install -q -r "$here/requirements.txt"
fi
cd "$here"
if [ -z "$only" ]; then
  if ! ls "$work"/usda/sr/*/food.csv >/dev/null 2>&1; then
    curl -fsS -o "$work/usda/sr.zip" https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip
    "$py" -m zipfile -e "$work/usda/sr.zip" "$work/usda/sr"
  fi
  "$py" fetch_wikidata.py "$work/wd"   # each answer is kept, so a stop goes on
  "$py" lexemes.py "$work/wd"
  "$py" corpus.py "$repo" "$work"
  nice -n 15 "$py" train.py "$work" "$work/build/model.npz"
  BITS=4 "$py" score.py "$repo/frontend/test/fixtures" "$work/build/trained_words.txt" "$work/build/model.npz"
  "$py" met.py "$work/build/trained_words.txt" "$repo/frontend/test"
fi
"$py" export.py "$work/build/model.npz" "$repo/frontend"
"$py" forms.py "$work/numbers.json" "$repo/frontend"   # asks Wikidata for new words only
# A browser has them as a file (web/known_words.txt).
(cd "$repo/frontend" && dart format lib/services/words/word_names.dart &&
  dart run tool/gen_web_words.dart)
