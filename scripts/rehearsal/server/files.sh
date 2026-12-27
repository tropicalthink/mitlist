#!/bin/bash
# files.sh: what the new web image answers for its own files, for the ones an
# open tab of the version before asks for, and for ones that are gone.
. "$(dirname "$0")/common.sh"
new=http://$(address new-frontend) old=http://$(address old-frontend) bad=0
is() { # is <what> <address> <status> <type> <Cache-Control>
  local got
  got=$(curl -s -o /dev/null -H 'Accept-Encoding: br, gzip' -w '%{http_code} %{content_type} %header{cache-control}' "$2")
  [[ "$got" == "$3"*"$4"*"$5" ]] || { echo "FAIL $1: $2 answers $got"; bad=1; }
}
page=$(curl -s "$new/")
files=$(grep -oE '"/(js|a|ck)/[A-Za-z0-9._/-]+[a-z]"' <<<"$page" | tr -d '"' | sort -u)
[ "$(wc -l <<<"$files")" -gt 5 ] || { echo "FAIL the page names no files"; exit 1; }
is 'the page' "$new/lists" 200 text/html must-revalidate
for f in $files; do is 'a file the page names' "$new$f" 200 '' immutable; done
is 'a part that is gone' "$new/js/1.0123456789ab.js" 404 '' no-store
# What the version before loads as it runs, from its own list of assets.
fonts=$(curl -s "$new/assets/FontManifest.json")
for f in $(curl -s "$old/assets/FontManifest.json" | grep -oE '"asset":"[^"]+"' | cut -d'"' -f4) FontManifest.json AssetManifest.bin.json; do
  # A font the new version gave up: a page of the old one that starts in these
  # seconds writes with another (the step tab loads such pages).
  case $f in *.ttf | *.otf) grep -qF "\"$f\"" <<<"$fonts" || { echo "note: $f is gone from the new version"; continue; } ;; esac
  [ "$(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$old/assets/$f" | grep -c html)" = 0 ] && is 'an old tab' "$new/assets/$f" 200 '' ''
done
for f in canvaskit/chromium/canvaskit.wasm sqlite3.wasm drift_worker.dart.js; do is 'an old tab' "$new/$f" 200 '' ''; done
is 'an old page caught by the change' "$new/flutter_bootstrap.js" 200 javascript no-store
[ $bad = 0 ] && echo "ok web files ($(wc -l <<<"$files") named by the page)"
exit $bad
