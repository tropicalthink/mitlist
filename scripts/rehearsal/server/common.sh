# Shared by the scripts here. Everything this makes is called mitlist-build-reh*.
set -uo pipefail
R=$HOME/mitlist-build/reh
P=mitlist-build-reh
NET=$P-net
PG1=$P-pg1
PG2=$P-pg2
CAPS=(--label mitlist-build=1 --cpu-shares 64 --network $NET)
# A version that is one image has no container for the web part.
address() {
  local name=$P-$1
  docker inspect "$name" >/dev/null 2>&1 || name=$P-${1%-frontend}-backend
  docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$name"
}

# One of mitlist's five slots on that machine, and only with memory to spare.
slot() {
  local i
  [ "$(df -BG --output=avail / | tail -1 | tr -dc 0-9)" -ge 25 ] || { echo "less than 25 GB free"; exit 3; }
  for _ in $(seq 120); do
    if [ "$(awk '/MemAvailable/ {print int($2/1048576)}' /proc/meminfo)" -ge 12 ]; then
      for i in 1 2 3 4 5; do exec 9>>"$HOME/mitlist-build/.build.lock.$i"; flock -n 9 && return; exec 9>&-; done
    fi
    sleep 15
  done
  echo "no slot in 30 minutes"; exit 4
}
