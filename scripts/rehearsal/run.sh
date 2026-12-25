#!/bin/bash
# Rehearses a release on a build server, from the checkout this file is in:
#
#   scripts/rehearsal/run.sh            everything, about an hour
#   scripts/rehearsal/run.sh images     only these steps, in this order
#
# Steps: ship images pair release migrate wayback failover nodes files apps tab
# and, only when asked for: clean.
# LIVE names the commit in production (default origin/prod), STORE the oldest
# app still in the stores, SELF the release a self-host may still run. The
# containers are stopped when it ends. See README.md.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
HOST=${REHEARSAL_HOST:-ada}
LIVE=${LIVE:-origin/prod}
NEW=${NEW:-HEAD}
STORE=${STORE:-622c73571}
SELF=${SELF:-v1.0.5}
AT=mitlist-build/reh
steps=("$@")
[ $# -gt 0 ] || steps=(ship images pair release migrate wayback failover nodes files apps tab)
results=() bad=0

server() { ssh "$HOST" "$1 bash $AT/server/$2"; }
check() { # check <name> <command...>
  local name=$1 start=$SECONDS
  shift
  echo "== $name"
  if "$@"; then results+=("ok    $name ($((SECONDS - start))s)"); else results+=("FAIL  $name"); bad=1; fi
}

ship() {
  git diff --quiet HEAD || echo "note: uncommitted changes are not in the rehearsal"
  ssh "$HOST" "mkdir -p $AT/out && rm -rf $AT/server $AT/live $AT/phones" || return 1
  tar -c server apps_test.dart heard_twice_test.dart | ssh "$HOST" "tar -x -C $AT" || return 1
  local pair name ref one
  for pair in "old:$LIVE" "new:$NEW" "store:$STORE" "self:$SELF"; do
    name=${pair%%:*} ref=${pair#*:}
    one=
    git -C ../.. cat-file -e "$ref:selfhost/Dockerfile" 2>/dev/null && one=selfhost
    git -C ../.. archive "$ref" backend frontend contracts $one \
      | ssh "$HOST" "rm -rf $AT/$name && mkdir -p $AT/$name && tar -x -C $AT/$name" || return 1
    git -C ../.. rev-parse "$ref" | ssh "$HOST" "tee $AT/$name.sha" | sed "s/^/$name: /"
  done
}
images() {
  local rc=0 part
  for part in backend frontend; do
    server '' "image.sh old $part" || rc=1
    server '' "image.sh new $part" || rc=1
  done
  server '' 'image.sh old one' || rc=1
  server '' 'image.sh new one' || rc=1
  server '' 'image.sh self backend' || rc=1
  return $rc
}
# The live version lets one address make only a few guests in a while, and the
# runs before used them up. Route again after it: its address may change.
fresh_guests() { ssh "$HOST" docker restart mitlist-build-reh-old-backend >/dev/null; }
apps() {
  local rc=0
  server '' 'route.sh new'
  server '' 'apps.sh store all LOSE=1' || rc=1
  server '' 'apps.sh old all LOSE=1' || rc=1
  server '' 'apps.sh store heard' || rc=1
  server '' 'apps.sh old heard' || rc=1
  server '' 'route.sh both'
  server PHONE=from-store 'apps.sh store queue' && server PHONE=from-store 'apps.sh new send LOSE=1' || rc=1
  fresh_guests
  server '' 'route.sh both'
  server PHONE=from-live 'apps.sh old queue' && server PHONE=from-live 'apps.sh new send LOSE=1' || rc=1
  fresh_guests
  server '' 'route.sh new old'
  server '' 'apps.sh new all LOSE=1 SERVER=live' || rc=1
  server '' 'route.sh new self'
  server PHONE=self 'apps.sh new all LOSE=1 SERVER=v1.0.5' || rc=1
  server '' 'route.sh new'
  return $rc
}
tab() {
  local tunnel rc
  PLAYWRIGHT=${PLAYWRIGHT:-$(find "$HOME/.npm/_npx" -maxdepth 3 -name playwright-core -printf '%h\n' 2>/dev/null | head -1)}
  [ -n "$PLAYWRIGHT" ] || { echo "needs playwright-core: npx playwright-core --version"; return 1; }
  ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:18990:127.0.0.1:18990 "$HOST" &
  tunnel=$!
  sleep 3
  kill -0 $tunnel 2>/dev/null || { echo "port 18990 is taken on this machine"; return 1; }
  PLAYWRIGHT=$PLAYWRIGHT REHEARSAL_HOST=$HOST node tab.mjs
  rc=$?
  kill $tunnel
  return $rc
}

trap "server '' 'power.sh stop' 2>/dev/null" EXIT
for step in "${steps[@]}"; do
  case $step in
    release | migrate | wayback | failover | nodes) server '' 'power.sh start db' ;;
    files | apps | tab) server '' 'power.sh start' ;;
  esac
  case $step in
    ship | images | apps | tab) check "$step" "$step" ;;
    pair | nodes | files | clean) check "$step" server '' "$step.sh" ;;
    release) check 'release: old and new side by side' server '' 'go.sh TestReleaseAndWayBack' ;;
    migrate) check 'migrate: a big database under load' server "REHEARSAL_PEOPLE=${REHEARSAL_PEOPLE:-4000}" 'go.sh TestMigratingUnderLoad' ;;
    wayback) check 'wayback: the old version on the new database' server '' 'go.sh TestOldVersionOnTheMigratedDatabase' ;;
    failover)
      check 'failover: the database moves to the other machine' server '' 'go.sh TestDatabaseMovesToTheOtherMachine'
      server '' pair.sh # the standby took over: make the pair anew
      ;;
    *) echo "no step called $step"; exit 2 ;;
  esac
done
echo
printf '%s\n' "${results[@]}"
exit $bad
