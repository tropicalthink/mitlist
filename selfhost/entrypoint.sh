#!/bin/sh
# Starts the web server beside the API. The API is the container's own
# process: it gets Docker's stop signal and finishes what is under way, with
# the web server still passing answers on, and the container ends with it.
# With arguments ("backup", "restore ...") only that command runs.
set -eu
[ $# -eq 0 ] || exec /app/mitlist-api "$@"
/docker-entrypoint.sh nginx -t -q # fills in the settings, then checks them
# Should the web server ever die, the container ends too and Docker starts it again.
(nginx -g 'daemon off;' || true; kill 1) &
exec /app/mitlist-api
