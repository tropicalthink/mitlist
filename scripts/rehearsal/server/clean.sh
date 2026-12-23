#!/bin/bash
# clean.sh: takes away everything the rehearsal made, except the shared caches.
. "$(dirname "$0")/common.sh"
docker ps -aq --filter label=mitlist-build=1 --filter "name=^/$P" | xargs -r docker rm -fv >/dev/null
docker volume rm $PG2 >/dev/null 2>&1
docker images -q "$P-*" | sort -u | xargs -r docker rmi -f >/dev/null
docker network rm $NET >/dev/null 2>&1
rm -rf "$R"
echo "ok cleaned"
