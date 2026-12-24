#!/bin/bash
# nodes.sh: the images of both versions, set up as the live compose file does, on
# one database: the old one made it, the new one migrates it. One address in
# front of them stands for the tunnel. Beside them the server of a self-host
# that stayed on the first release (self).
. "$(dirname "$0")/common.sh"
docker rm -f $P-front $P-old-backend $P-new-backend $P-old-frontend $P-new-frontend $P-self-backend >/dev/null 2>&1
docker exec $PG1 psql -U postgres -qc "DROP DATABASE IF EXISTS live WITH (FORCE)" -c "CREATE DATABASE live" \
  -c "DROP DATABASE IF EXISTS self WITH (FORCE)" -c "CREATE DATABASE self" 2>/dev/null || exit 1
cat >"$R/node.env" <<E
DATABASE_URL=postgres://postgres:pw@$PG1:5432,$PG2:5432/live?target_session_attrs=read-write&connect_timeout=3&sslmode=disable
ENVIRONMENT=production
WARM_CACHE_ON_STARTUP=false
LOG_LEVEL=WARNING
FRONTEND_URL=http://app.mitlist.test
PUBLIC_API_URL=http://api.mitlist.test
CORS_ORIGINS=http://app.mitlist.test
SECRET_KEY=rehearsal-only-secret-key-0123456789abcdef
SESSION_SECRET_KEY=rehearsal-only-session-key-0123456789abcd
GUEST_AUTH_ENABLED=true
PASSWORD_AUTH_ENABLED=true
STORAGE_LOCAL_PATH=/app/data/uploads
GUEST_CREATE_IP_HOURLY_LIMIT=0
GUEST_CREATE_IP_HOURLY_LIMIT_WITH_INSTALL=0
TRUSTED_PROXIES=127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16
E
one() { docker image inspect "$P-one:$1" >/dev/null 2>&1; }
backend() {
  local image=$P-backend:$1 also=()
  if one "$1"; then image=$P-one:$1 also=(--network-alias "$P-$1-frontend"); fi
  docker rm -f "$P-$1-backend" >/dev/null 2>&1
  docker run -d --name "$P-$1-backend" "${CAPS[@]}" "${also[@]}" --memory 512m --env-file "$R/node.env" "${@:3}" -e "RUN_MIGRATIONS_ON_STARTUP=$2" "$image" >/dev/null
  for i in $(seq 120); do
    docker exec "$P-$1-backend" wget -qO- http://localhost:8000/healthz >/dev/null 2>&1 && { echo "ok the $1 server is up after ${i}s"; return; }
    sleep 1
  done
  docker logs --tail 20 "$P-$1-backend"; echo "FAIL the $1 server does not come up"; exit 1
}
backend old true
backend old false
for v in old new; do one $v || docker run -d --name "$P-$v-frontend" "${CAPS[@]}" --memory 128m "$P-frontend:$v" >/dev/null; done
backend new true
# A self-host that never updated has its own database.
backend self true -e "$(sed -n 's#/live?#/self?#p' "$R/node.env")"
mkdir -p "$R/front"
docker run -d --name $P-front "${CAPS[@]}" --memory 64m -p 127.0.0.1:18990:80 -v "$R/front:/etc/nginx/conf.d" nginx:1.29-alpine >/dev/null
bash "$(dirname "$0")/route.sh" new
