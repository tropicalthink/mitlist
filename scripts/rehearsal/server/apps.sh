#!/bin/bash
# apps.sh <store|old|new> <all|queue|send|heard> [LOSE=1 ...]: apps_test.dart (heard:
# heard_twice_test.dart) with that version's own app code. PHONE names the
# database it leaves or finds.
. "$(dirname "$0")/common.sh"
which=$1 mode=$2 log=$R/out/app-$1-$2-${PHONE:-$(date +%H%M%S)}.log; shift 2
slot
of=apps_test.dart; [ "$mode" = heard ] && of=heard_twice_test.dart
mkdir -p "$R/$which/frontend/test/rehearsal" "$R/phones"
cp "$R/$of" "$R/$which/frontend/test/rehearsal/"
envs=(); for e in "$@"; do envs+=(-e "$e"); done
phone=/phones/${PHONE:-$which}
docker run --rm --init --name "$P-app" "${CAPS[@]}" --cpus 3 --memory 6g --add-host "api.mitlist.test:$(address front)" \
  -v "$R/$which:/src" -v "$R/phones:/phones" -v mitlist-build-pubcache:/pubcache -e PUB_CACHE=/pubcache -w /src/frontend \
  -e "MODE=$mode" -e "DB=$phone.sqlite" -e "STATE=$phone.json" "${envs[@]}" mitlist-build-flutter:3.47.6 timeout 900 bash -c '
    [ -f .dart_tool/package_config.json ] || flutter pub get >/dev/null 2>&1
    [ -f lib/l10n/app_localizations.dart ] || flutter gen-l10n >/dev/null 2>&1
    flutter test --dart-define=API_BASE_URL=http://api.mitlist.test --reporter expanded test/rehearsal/'"$of" >"$log" 2>&1
rc=$?
if [ $rc = 0 ]; then
  echo "ok the $which app, $mode ${PHONE:-}: $(grep -E 'changes waiting|answers lost|events again' "$log" | sed 's/waiting:.*/waiting/' | paste -sd' ')"
else
  sed 's/\x1b\[[0-9;]*m//g' "$log" | grep -E '^(REFUSED|STILL WAITING)|Expected|Actual|Error|Failed|Which|differ|at location' | cut -c1-900 | head -30
  echo "FAIL the $which app, $mode ${PHONE:-} ($log)"
fi
exit $rc
