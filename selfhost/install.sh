#!/bin/sh
# Installs mitlist on this machine, in the folder ./mitlist:
#
#   curl -fsSL https://mitlist.me/install.sh | sh
#
# It asks one question (how people will open it), writes a short .env, starts
# everything and says which address to open. Run it again at any time: it
# keeps every setting and all data. Nothing outside the folder is touched.
#
# Without questions: MITLIST_URL=https://mitlist.example.com sh install.sh
#   HTTPS=caddy   this machine makes the certificate (ports 80 and 443)
#   HTTPS=proxy   something in front of it already does (default)
#   MITLIST_DIR   another folder than ./mitlist
#   MITLIST_TAG   another version than the newest
#   MITLIST_IMAGE another image, for example one you built (docs/SELF_HOSTING.md)
#   MITLIST_FILES a folder or address with compose.yaml and mitlist
set -eu

FILES=${MITLIST_FILES:-https://github.com/tropicalthink/mitlist/releases/latest/download}
case "$FILES" in *://* | /*) ;; *) FILES=$(pwd)/$FILES ;; esac
DIR=${MITLIST_DIR:-mitlist}

say() { printf '%s\n' "$*"; }
stop() { printf '\n%s\n' "$1" >&2; shift; for line in "$@"; do printf '  %s\n' "$line" >&2; done; exit 1; }
# Piped into sh, the script itself is standard input: answers come from the
# terminal. Without one, every question takes its default.
if [ -t 0 ]; then TTY=/dev/stdin
elif (exec </dev/tty) 2>/dev/null; then TTY=/dev/tty
else TTY=; fi
ask() { # question default
  if [ -z "$TTY" ]; then answer=$2; return; fi
  printf '%s ' "$1"
  read -r answer <"$TTY" || answer=
  answer=${answer:-$2}
}
fetch() { # address-or-path file
  case "$1" in *://*) ;; *) cp "$1" "$2"; return ;; esac
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"; else wget -qO "$2" "$1"; fi
}
# >>> squirrel: made by brand/tools/terminal.mjs from the drawing; change it there, not here.
# Only for a terminal that shows colour, never in output a program reads. Says whether it drew.
squirrel() {
  [ -t 1 ] || return 1
  [ -z "${NO_COLOR:-}" ] || return 1
  case "${COLORTERM:-}/${TERM:-dumb}" in
    */dumb) return 1 ;;
    truecolor/* | 24bit/*) printf '\n    \033[38;2;249;115;22m▄▄███████▄▄▄\033[0m\n   \033[38;2;249;115;22m██\033[48;2;216;68;16m▀\033[38;2;216;68;16;49m█▀\033[48;2;249;115;22m▀\033[49m▀▀▀▀\033[38;2;249;115;22m▀█▀▀\033[0m\n  \033[38;2;249;115;22m██\033[38;2;216;68;16m██  \033[38;2;249;115;22m██▄▄▄██\033[0m\n  \033[38;2;249;115;22m██\033[38;2;216;68;16m█  \033[38;2;249;115;22m█\033[48;2;255;230;191m▀▀\033[49m███\033[48;2;255;230;191m▀▀\033[49m█\033[0m\n  \033[38;2;249;115;22m██\033[38;2;216;68;16m█▄ \033[38;2;249;115;22m█\033[38;2;255;230;191;48;2;249;115;22m▀\033[38;2;34;27;23m▀\033[38;2;249;115;22;48;2;255;230;191m▀\033[48;2;34;27;23m▀\033[48;2;255;230;191m▀\033[38;2;34;27;23;48;2;249;115;22m▀\033[38;2;255;230;191m▀\033[38;2;249;115;22;49m█\033[0m\n  \033[38;2;249;115;22m██\033[38;2;216;68;16m██▄\033[38;2;249;115;22m▄██\033[38;2;255;230;191;48;2;117;48;21m▀▀▀\033[38;2;249;115;22;49m██\033[0m\n   \033[38;2;249;115;22m██\033[38;2;216;68;16m█\033[48;2;249;115;22m▀\033[38;2;249;115;22;49m███\033[38;2;117;48;21;48;2;255;190;82m▀▀▀\033[38;2;249;115;22;49m██\033[0m\n    \033[38;2;249;115;22m▀█████\033[38;2;255;190;82;48;2;249;115;22m▀\033[49m█\033[48;2;249;115;22m▀\033[38;2;249;115;22;49m██▄\033[0m\n' ;;
    *256color*) printf '\n    \033[38;5;208m▄▄███████▄▄▄\033[0m\n   \033[38;5;208m██\033[48;5;166m▀\033[38;5;166;49m█▀\033[48;5;208m▀\033[49m▀▀▀▀\033[38;5;208m▀█▀▀\033[0m\n  \033[38;5;208m██\033[38;5;166m██  \033[38;5;208m██▄▄▄██\033[0m\n  \033[38;5;208m██\033[38;5;166m█  \033[38;5;208m█\033[48;5;223m▀▀\033[49m███\033[48;5;223m▀▀\033[49m█\033[0m\n  \033[38;5;208m██\033[38;5;166m█▄ \033[38;5;208m█\033[38;5;223;48;5;208m▀\033[38;5;234m▀\033[38;5;208;48;5;223m▀\033[48;5;234m▀\033[48;5;223m▀\033[38;5;234;48;5;208m▀\033[38;5;223m▀\033[38;5;208;49m█\033[0m\n  \033[38;5;208m██\033[38;5;166m██▄\033[38;5;208m▄██\033[38;5;223;48;5;94m▀▀▀\033[38;5;208;49m██\033[0m\n   \033[38;5;208m██\033[38;5;166m█\033[48;5;208m▀\033[38;5;208;49m███\033[38;5;94;48;5;215m▀▀▀\033[38;5;208;49m██\033[0m\n    \033[38;5;208m▀█████\033[38;5;215;48;5;208m▀\033[49m█\033[48;5;208m▀\033[38;5;208;49m██▄\033[0m\n' ;;
    *) return 1 ;;
  esac
}
# <<< squirrel
squirrel || true

# --- Docker -------------------------------------------------------------------
if ! command -v docker >/dev/null 2>&1; then
  [ "$(uname -s)" = Linux ] || stop "mitlist runs in Docker, which is not installed yet." \
    "Install Docker Desktop from https://docs.docker.com/get-started/get-docker/ and start it," "then run this again."
  say "mitlist runs in Docker, which is not installed yet."
  answer=n
  [ -z "$TTY" ] || ask "Install it now with Docker's own script (get.docker.com)? [Y/n]" y
  case "$answer" in
    [Nn]*) stop "Install Docker, then run this again:" "curl -fsSL https://get.docker.com | sudo sh" ;;
  esac
  fetch https://get.docker.com /tmp/get-docker.$$
  if [ "$(id -u)" = 0 ]; then sh /tmp/get-docker.$$; else sudo sh /tmp/get-docker.$$; fi
  rm -f /tmp/get-docker.$$
fi
if ! docker info >/dev/null 2>&1; then
  if docker info 2>&1 | grep -qi 'permission denied'; then
    stop "You may not use Docker yet." "Let yourself in, once:  sudo usermod -aG docker $(id -un)" \
      "Then sign out and in again, and run this again."
  fi
  stop "Docker is installed but not running." "Start it (sudo systemctl start docker, or open Docker Desktop), then run this again."
fi
docker compose version >/dev/null 2>&1 || stop "Docker is here, but its compose plugin is not." \
  "Install it: https://docs.docker.com/compose/install/linux/ (often: sudo apt install docker-compose-plugin)" "Then run this again."

# --- Files --------------------------------------------------------------------
mkdir -p "$DIR/backups"
cd "$DIR"
fresh=yes
[ -s .env ] && fresh=
touch .env
chmod 600 .env
for f in compose.yaml mitlist; do
  if ! fetch "$FILES/$f" ".$f.new" || [ ! -s ".$f.new" ]; then
    rm -f ".$f.new"
    stop "Could not download $FILES/$f" "Check that this machine can reach the internet, then run this again."
  fi
done
# A compose file someone has changed is theirs: the new one goes beside it.
if [ -f compose.yaml ] && ! cmp -s compose.yaml .compose.yaml.new &&
  [ "$(cksum <compose.yaml)" != "$(cat .compose.sum 2>/dev/null)" ]; then
  mv .compose.yaml.new compose.yaml.new
  say "You changed compose.yaml, so it stays. The new one is in compose.yaml.new."
else
  mv .compose.yaml.new compose.yaml
  cksum <compose.yaml >.compose.sum
fi
mv .mitlist.new mitlist
chmod +x mitlist

get() { sed -n "s/^$1=//p" .env | tail -n 1; }
put() { # NAME value: only when .env does not say already
  [ -n "$(get "$1")" ] || printf '%s=%s\n' "$1" "$2" >>.env
}
random() { LC_ALL=C tr -dc 'a-f0-9' </dev/urandom | head -c "$1"; }

# --- What is already here -----------------------------------------------------
project=$(get COMPOSE_PROJECT_NAME)
if [ -n "$fresh" ]; then
  # A database from an earlier try keeps the password it was made with.
  if docker volume inspect "${project:-mitlist}_postgres-data" >/dev/null 2>&1; then
    stop "There is already a mitlist database on this machine (Docker volume ${project:-mitlist}_postgres-data)." \
      "To keep it, copy the .env it was used with into $(pwd) and run this again." \
      "To start over and lose what is in it: docker volume rm ${project:-mitlist}_postgres-data"
  fi
  put POSTGRES_PASSWORD "$(random 48)"
fi

# --- One question -------------------------------------------------------------
lan_ip() {
  ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -n 1 | grep . ||
    hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+\.' | head -n 1 | grep . ||
    ipconfig getifaddr en0 2>/dev/null || echo 127.0.0.1
}
port_taken() {
  if command -v ss >/dev/null 2>&1; then ss -Hltn "sport = :$1" 2>/dev/null | grep -q .
  elif command -v nc >/dev/null 2>&1; then nc -z 127.0.0.1 "$1" 2>/dev/null
  else return 1; fi
}
free_port() {
  p=8080
  while port_taken "$p"; do p=$((p + 1)); done
  echo "$p"
}
running() { [ -n "$(docker compose ps -q mitlist 2>/dev/null)" ]; }

url=${MITLIST_URL:-}
unset MITLIST_URL
if [ -z "$url" ]; then url=$(get MITLIST_URL); fi
https=${HTTPS:-}
if [ -z "$url" ]; then
  port=$(get MITLIST_PORT)
  port=${port:-$(free_port)}
  home="http://$(lan_ip):$port"
  tail_name=
  if command -v tailscale >/dev/null 2>&1; then
    tail_name=$(tailscale status --json 2>/dev/null | tr -d '\n' | sed -n 's/.*"Self": *{[^}]*"DNSName": *"\([^"]*\)\.".*/\1/p')
  fi
  say ""
  say "How will your household open mitlist?"
  say ""
  say "  1  In a browser at home, at $home"
  say "     Ready at once. The phone app, installing the web app, the camera and"
  say "     notifications need one of the others; you can switch at any time."
  if [ -n "$tail_name" ]; then
    say "  2  Through Tailscale, at https://$tail_name"
  else
    say "  2  Through Tailscale (free, no open ports; install it first: tailscale.com/download)"
  fi
  say "  3  At my own domain. This machine makes the certificate (ports 80 and 443 open)"
  say "  4  At my own domain, through a proxy or tunnel I already have"
  say ""
  ask "1, 2, 3 or 4? [1]" 1
  case "$answer" in
    2)
      [ -n "$tail_name" ] || stop "Tailscale is not running on this machine." \
        "Install it from https://tailscale.com/download, run: sudo tailscale up" "then run this again."
      url="https://$tail_name"
      put MITLIST_PORT "$port"
      say "Sending https://$tail_name to mitlist ..."
      tailscale serve --bg "$port" >/dev/null 2>&1 || sudo tailscale serve --bg "$port" ||
        stop "Tailscale would not serve it." "Run this and follow what it says: sudo tailscale serve --bg $port" "Then run this again."
      ;;
    3 | 4)
      [ "$answer" = 3 ] && https=caddy
      while [ -z "$url" ]; do
        ask "Which domain? (for example mitlist.example.com)" ""
        [ -n "$answer" ] || [ -n "$TTY" ] || stop "No domain was given."
        url=$answer
      done
      url="https://${url#http*://}"
      put MITLIST_PORT "$port"
      ;;
    *) url=$home; put MITLIST_PORT "$port" ;;
  esac
fi
url=$(printf '%s' "$url" | sed 's:/*$::')
case "$url" in
  https://*) put MITLIST_BIND 127.0.0.1 ;;
  http://*)
    p=$(printf '%s' "$url" | sed -n 's#^http://[^/]*:\([0-9]*\)$#\1#p')
    put MITLIST_BIND 0.0.0.0
    put MITLIST_PORT "${p:-80}"
    ;;
  *) stop "The address has to start with http:// or https:// (it is '$url')." ;;
esac
if [ "$(get MITLIST_URL)" != "$url" ]; then
  grep -v '^MITLIST_URL=' .env >.env.new || true
  printf 'MITLIST_URL=%s\n' "$url" >>.env.new
  mv .env.new .env
  chmod 600 .env
fi
if [ "$https" = caddy ]; then
  put COMPOSE_PROFILES https
  if ! running; then
    for p in 80 443; do
      port_taken "$p" && stop "Port $p on this machine is taken by another program." \
        "Use that program (a proxy, most likely) and choose 4, or stop it and run this again."
    done
  fi
fi
if [ -n "${MITLIST_IMAGE:-}" ]; then put MITLIST_IMAGE "$MITLIST_IMAGE"; fi
if [ -n "${MITLIST_TAG:-}" ]; then put MITLIST_TAG "$MITLIST_TAG"; fi
unset MITLIST_IMAGE MITLIST_TAG

# --- Start --------------------------------------------------------------------
say ""
say "Downloading and starting mitlist ..."
./mitlist pull || stop "Could not download mitlist." \
  "The line above says why. If it says denied or not found, there is no such version: check MITLIST_TAG in .env."
exec ./mitlist start
