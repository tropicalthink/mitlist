#!/bin/bash
# power.sh start|stop [db]: the rehearsal's own containers (db: only the
# databases), so that they only take memory while a step runs.
. "$(dirname "$0")/common.sh"
names=$(docker ps -a --format '{{.Names}}' | grep "^$P-")
[ -n "$names" ] || exit 0
if [ "$1" = stop ]; then
  docker stop -t 15 $names >/dev/null
else
  docker start $(grep -E -- '-pg[12]$' <<<"$names") >/dev/null 2>&1
  for _ in $(seq 60); do docker exec $PG1 pg_isready -q -h 127.0.0.1 -U postgres 2>/dev/null && break; sleep 1; done
  [ "${2:-}" = db ] && exit 0
  servers=$(grep -vE -- '-pg[12]$|-front$' <<<"$names")
  [ -z "$servers" ] || docker start $servers >/dev/null
  # Last: it looks the others' addresses up as it starts.
  docker start $P-front >/dev/null 2>&1
  sleep 3
fi
exit 0
