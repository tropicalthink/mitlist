#!/bin/sh
# How many people fit on a small machine (plans/074-lean.md). Starts a Postgres
# of one core and 1 GB and runs the API of this checkout beside it in one core
# and 512 MB; backend/cmd/api/crowd_test.go says what the people do.
#
#   scripts/people.sh                          the ramp
#   MITLIST_PEOPLE=300,600 scripts/people.sh   these many at once
#   MITLIST_PEOPLE_COST=1 scripts/people.sh    what one request costs, per route
#   MITLIST_PEOPLE_IDLE=1 scripts/people.sh    what nobody, and a thousand open apps, cost
#   MITLIST_PEOPLE_OPENING=1 scripts/people.sh what opening the app, and a tick, ask for
#   scripts/people.sh stop                     removes the database
#
# Postgres keeps its data in memory (about 2 GB beside its 1 GB): what a disk
# would add is not measured, the bytes it would have to write are. A commit
# waits 10 ms, as production's does for the standby (MITLIST_SPEED_COMMIT).
# Each run starts from the same freshly seeded database. PEOPLE_PORT is its port;
# PEOPLE_SQL is run on it first (to try an index or a setting).
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
port=${PEOPLE_PORT:-55497}
name=mitlist-$port-pg
if [ "${1:-}" = stop ]; then
    docker rm -f "$name" mitlist-people-api >/dev/null 2>&1 || true
    exit 0
fi
if ! docker inspect "$name" >/dev/null 2>&1; then
    docker run -d --name "$name" --cpus 1 --memory 3g --memory-swap 3g --shm-size 256m -p "127.0.0.1:$port:5432" \
        -e POSTGRES_USER=mitlist -e POSTGRES_PASSWORD=mitlist -e POSTGRES_DB=mitlist_test \
        --tmpfs /var/lib/postgresql/data postgres:16-alpine \
        -c shared_preload_libraries=pg_stat_statements -c pg_stat_statements.track_planning=on -c max_wal_size=256MB >/dev/null
    until docker exec "$name" pg_isready -h 127.0.0.1 -U mitlist >/dev/null 2>&1; do sleep 1; done
fi
export MITLIST_PEOPLE_PG=$name TEST_DATABASE_URL="postgres://mitlist:mitlist@127.0.0.1:$port/mitlist_test?sslmode=disable"
sql() { docker exec "$name" psql -q -h 127.0.0.1 -U mitlist -d mitlist_test -Atc "$1"; }
[ -n "${MITLIST_PEOPLE_COST:-}${MITLIST_PEOPLE_IDLE:-}${MITLIST_PEOPLE_OPENING:-}" ] || export MITLIST_PEOPLE="${MITLIST_PEOPLE:-250,500,1000,1500,2000,3000}"
cd "$here/backend"
if [ -z "$(sql "SELECT 1 FROM pg_database WHERE datname = 'mitlist_seeded'")" ]; then
    MITLIST_PEOPLE_SEED=1 go test ./cmd/api -run '^TestCrowdSeed$' -count=1 -v -timeout 30m
    sql "ALTER DATABASE mitlist_speed RENAME TO mitlist_seeded"
fi
sql "DROP DATABASE IF EXISTS mitlist_speed WITH (FORCE)"
sql "CREATE DATABASE mitlist_speed TEMPLATE mitlist_seeded"
# The seeded reminders of the past would all go out in the first minutes.
docker exec "$name" psql -q -h 127.0.0.1 -U mitlist -d mitlist_speed -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements" \
    -c "UPDATE pinwall_posts SET reminder_sent_at = remind_at WHERE remind_at < now() + interval '1 day'" ${PEOPLE_SQL:+-c "$PEOPLE_SQL"}
DATABASE_URL="postgres://mitlist:mitlist@127.0.0.1:$port/mitlist_speed?sslmode=disable" go run ./cmd/migrate up
go test ./cmd/api -run '^TestCrowd' -count=1 -v -timeout 120m
