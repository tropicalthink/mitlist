#!/bin/bash
# go.sh <test name>: a test of backend/internal/faults, with the live version's
# own binary and migrations beside the new one's.
. "$(dirname "$0")/common.sh"
slot
if [ ! -x "$R/live/mitlist-api" ]; then
  mkdir -p "$R/live"
  c=$(docker create --label mitlist-build=1 $P-backend:old)
  docker cp -q "$c:/app/mitlist-api" "$R/live/" && docker cp -q "$c:/app/migrations" "$R/live/"
  docker rm "$c" >/dev/null
fi
log=$R/out/go-$1.log
docker run --rm --init --name "$P-go" "${CAPS[@]}" --cpus 6 --memory 8g -v "$R/new:/src" -v "$R/live:/live:ro" \
  -v mitlist-build-gocache:/root/.cache/go-build -v mitlist-build-gomod:/go/pkg/mod -w /src/backend \
  -e MITLIST_FAULTS=1 -e GOFLAGS=-buildvcs=false -e "REHEARSAL_PEOPLE=${REHEARSAL_PEOPLE:-4000}" \
  -e MITLIST_OLD_API_BIN=/live/mitlist-api -e MITLIST_OLD_MIGRATIONS=/live/migrations \
  -e "TEST_DATABASE_URL=postgres://postgres:pw@$PG1:5432/mitlist_test?sslmode=disable" \
  -e "MITLIST_STANDBY_URL=postgres://postgres:pw@$PG2:5432/mitlist_test?sslmode=disable" \
  golang:1.27 timeout 1500 go test -p 1 -count 1 -timeout 24m ./internal/faults -v -run "^$1$" >"$log" 2>&1
rc=$?
grep -E '_test\.go:[0-9]+: |^(---|FAIL|ok|panic)|Error' "$log" | cut -c1-300 | head -60
[ $rc = 0 ] && echo "ok $1" || echo "FAIL $1 ($log)"
exit $rc
