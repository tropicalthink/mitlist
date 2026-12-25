#!/bin/sh
# Prints the release page's text: a version's part of CHANGELOG.md, its links
# made absolute.
#   scripts/release_notes.sh 1.2.0
set -eu
cd "$(dirname "$0")/.."
notes=$(awk -v v="$1" '
  /^## / { on = index($0, "[" v "]") > 0; next }
  /^\[[^]]*\]: / { next }
  on
' CHANGELOG.md | sed "s#](\([a-zA-Z0-9_./-]*\.md\))#](https://github.com/tropicalthink/mitlist/blob/new-main-fr/\1)#g")
[ -n "$(printf '%s' "$notes" | tr -d '[:space:]')" ] || {
  echo "CHANGELOG.md has nothing under [$1]" >&2
  exit 1
}
printf '%s\n' "$notes"
