#!/bin/bash
# route.sh <old|new|both|none> [the same for the API]: which version answers
# app.mitlist.test and api.mitlist.test. "both" picks one per request.
. "$(dirname "$0")/common.sh"
to() {
  case $1 in
    both) echo "server $P-old-$2 max_fails=0; server $P-new-$2 max_fails=0;" ;;
    none) echo "server 127.0.0.1:9;" ;;
    *) echo "server $P-$1-$2 max_fails=0;" ;;
  esac
}
mkdir -p "$R/front"
cat >"$R/front/default.conf" <<E
upstream web { random; $(to "$1" frontend:80) }
upstream api { random; $(to "${2:-$1}" backend:8000) }
proxy_next_upstream off;
proxy_set_header Host \$host;
proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
proxy_http_version 1.1;
proxy_set_header Connection "";
proxy_buffering off;
proxy_read_timeout 1h;
server { listen 80; server_name app.mitlist.test; location / { proxy_pass http://web; } }
server { listen 80; server_name api.mitlist.test; client_max_body_size 32m; location / { proxy_pass http://api; } }
E
docker restart -t 1 $P-front >/dev/null 2>&1 && sleep 1
exit 0
