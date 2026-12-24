#!/bin/bash
# The stage: a throwaway mitlist with a made-up household, on this machine only.
#   ./stage.sh up      the app and its database, on port 8791
#   ./stage.sh seed    a fresh household (sign-ins and ids in $WORK/stage/stage.json)
#   ./stage.sh down    removes both, their network and everything in them
set -euo pipefail
cd "$(dirname "$0")"
WORK=${WORK:-/mnt/data/mitlist-work/film}
case ${1:?up, seed or down} in
  up)
    docker network inspect mitfilm-net >/dev/null 2>&1 || docker network create mitfilm-net
    docker run -d --name mitfilm-db --network mitfilm-net --memory 400m --cpus 1 -e POSTGRES_USER=mitlist -e POSTGRES_PASSWORD=mitlist -e POSTGRES_DB=mitlist postgres:16-alpine
    until docker exec mitfilm-db pg_isready -h 127.0.0.1 -U mitlist; do sleep 1; done
    # The browser is told that home.example is this machine (phone.mjs).
    docker run -d --name mitfilm-app --network mitfilm-net --memory 700m --cpus 1 -p 127.0.0.1:8791:80 \
      -e ENVIRONMENT=production -e FRONTEND_URL=http://home.example:8791 -e PUBLIC_API_URL=http://home.example:8791 \
      -e DATABASE_URL='postgres://mitlist:mitlist@mitfilm-db:5432/mitlist?sslmode=disable' -e RUN_MIGRATIONS_ON_STARTUP=true \
      -e KEYS_PATH=/app/data/keys -e STORAGE_LOCAL_PATH=/app/data/uploads -e PASSWORD_AUTH_ENABLED=true -e GUEST_AUTH_ENABLED=true \
      -e SIGNUP_MODE=open -e UPDATE_CHECK=false -e LOG_LEVEL=WARNING ghcr.io/tropicalthink/mitlist:1.2.0
    until curl -sf http://localhost:8791/healthz; do sleep 1; done ;;
  seed)
    mkdir -p "$WORK/stage"
    STAGE="$WORK/stage/stage.json" node seed.mjs http://localhost:8791
    # What the API cannot say afterwards: when things happened, and which day a turn falls on.
    docker exec -i mitfilm-db psql -q -U mitlist < settle.sql ;;
  down) docker rm -f -v mitfilm-app mitfilm-db; docker network rm mitfilm-net ;;
esac
