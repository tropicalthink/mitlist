#!/bin/bash
# pair.sh: a Postgres 17 primary and its synchronous standby, made anew.
. "$(dirname "$0")/common.sh"
I=postgres:17-alpine
ready() { for _ in $(seq 60); do docker exec "$1" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1 && return; sleep 1; done; exit 1; }
docker network inspect $NET >/dev/null 2>&1 || docker network create --label mitlist-build=1 $NET >/dev/null
docker rm -fv $PG1 $PG2 >/dev/null 2>&1
docker volume rm $PG2 >/dev/null 2>&1
docker run -d --name $PG1 "${CAPS[@]}" --cpus 2 --memory 1g -e POSTGRES_PASSWORD=pw -e POSTGRES_DB=mitlist_test $I \
  -c wal_level=replica -c max_wal_senders=5 -c hot_standby=on -c max_connections=200 >/dev/null || exit 1
ready $PG1
docker exec $PG1 sh -c 'echo "host replication postgres all scram-sha-256" >>/var/lib/postgresql/data/pg_hba.conf; psql -U postgres -qAtc "SELECT pg_reload_conf()"' >/dev/null
docker volume create --label mitlist-build=1 $PG2 >/dev/null
docker run --rm --name $P-basebackup "${CAPS[@]}" -v $PG2:/d -e PGPASSWORD=pw $I sh -c \
  "pg_basebackup -h $PG1 -U postgres -D /d -R -X stream && chown -R postgres:postgres /d && chmod 700 /d" || exit 1
docker run -d --name $PG2 "${CAPS[@]}" --cpus 2 --memory 1g -v $PG2:/var/lib/postgresql/data $I -c max_connections=200 >/dev/null || exit 1
ready $PG2
docker exec $PG1 psql -U postgres -qAtc "ALTER SYSTEM SET synchronous_standby_names='*'" -c "SELECT pg_reload_conf()" >/dev/null
for _ in $(seq 20); do
  [ "$(docker exec $PG1 psql -U postgres -Atc 'SELECT sync_state FROM pg_stat_replication')" = sync ] && { echo "ok database pair"; exit 0; }
  sleep 1
done
echo "FAIL the standby is not synchronous"; exit 1
