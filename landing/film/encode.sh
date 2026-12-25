#!/bin/bash
# Renders film.html in parts and makes the files for the page:  WORK=... ./encode.sh film-1 [wide|tall]
# A part that is there already is kept, so a broken-off run goes on where it stopped. Two cores and about 2 GB.
set -euo pipefail
name=${1:?name, e.g. film-1}; export CUT=${2:-wide}; here=$(cd "$(dirname "$0")" && pwd); export WORK=${WORK:-/mnt/data/mitlist-work/film}
[ "$CUT" = tall ] && name=$name-tall
parts=$WORK/parts/$name; out=$WORK/out; mkdir -p "$parts" "$out"; step=${STEP:-400}
frames=$(node "$here/render.mjs" frames | tail -1)
: > "$parts/list.txt"
for ((f = 0; f < frames; f += step)); do
  to=$((f + step < frames ? f + step : frames)); part=$parts/$(printf %05d $f).mp4
  for try in 1 2 3; do
    [ -f "$part" ] && [ "$(ffprobe -v error -count_packets -show_entries stream=nb_read_packets -of csv=p=0 "$part")" = $((to - f)) ] && break
    node "$here/render.mjs" seg $f $to "$part" || rm -f "$part"
  done
  [ -f "$part" ] || { echo "part $f failed three times"; exit 1; }
  echo "file '$part'" >> "$parts/list.txt"
done
master=$out/$name-master.mp4
ffmpeg -y -loglevel error -f concat -safe 0 -i "$parts/list.txt" -c copy "$master"
have=$(ffprobe -v error -count_packets -show_entries stream=nb_read_packets -of csv=p=0 "$master")
[ "$have" = "$frames" ] || { echo "$have of $frames frames"; exit 1; }
colours="-color_range tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 -an -movflags +faststart"
ffmpeg -y -loglevel error -i "$master" -threads 3 -c:v libsvtav1 -preset 5 -crf ${AV1:-44} -g 240 -pix_fmt yuv420p10le -svtav1-params tune=0:lp=3 $colours "$out/$name.av1.mp4"
# Phones without AV1 are the older ones: half the pictures.
rate=60; [ "$CUT" = tall ] && rate=30
ffmpeg -y -loglevel error -i "$master" -threads 3 -r $rate -c:v libx264 -preset slow -refs 4 -level 4.2 -crf ${H264:-27} -g 240 -pix_fmt yuv420p $colours "$out/$name.mp4"
# The picture before it plays is the film's own.
ffmpeg -y -loglevel error -ss ${POSTER:-26.1} -i "$master" -frames:v 1 -vf scale=in_color_matrix=bt709:in_range=tv,format=bgra -c:v libwebp -quality 82 "$out/$name.webp"
ls -l "$out/$name".*
