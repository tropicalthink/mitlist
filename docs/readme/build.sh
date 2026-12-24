#!/usr/bin/env bash
# Makes the README's pictures from real app screens, in light and dark.
# Draw the screens first, in frontend/:
#   SITE_SHOTS=1 flutter test --name en test/zz_site_shots
# Needs chromium and ImageMagick.
set -euo pipefail
cd "$(dirname "$0")"
chrome=$(command -v chromium || command -v google-chrome)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

shoot() { # page, width, height, name, scale
  "$chrome" --headless=new --no-sandbox --hide-scrollbars --allow-file-access-from-files \
    --default-background-color=00000000 --force-device-scale-factor="$5" --window-size="$2,$3" \
    --virtual-time-budget=4000 --screenshot="$tmp/$4.png" "file://$PWD/$1" >/dev/null 2>&1
  convert "$tmp/$4.png" -define webp:method=6 -quality 88 "$4.webp"
}

for theme in light dark; do
  shoot "hero.html?theme=$theme" 1280 660 "hero-$theme" 1.5
  for screen in list-before money-receipt chores-after meals home calendar; do
    shoot "phone.html?theme=$theme&screen=$screen" 300 631 "$screen-$theme" 2
  done
done
