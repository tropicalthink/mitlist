#!/bin/bash
# From an empty rented Ubuntu machine with an NVIDIA card to readers to score.
#
#   ./run.sh WORK              all of it, LIMIT_HOURS (8) at the most
#   DRY=1 ./run.sh WORK        only the dry run: installs, 60 seconds of training
#                              on drawn lines, an ONNX file that answers the same
#
# Run it again after a stop: what is finished stays, a training goes on from its
# last save. Everything is said in WORK/log.txt; what to copy back is
# WORK/result.tar. The big download starts at once and runs beside the rest.
set -euo pipefail
KIT=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"; WORK=$(cd "$1" && pwd)
LIMIT_HOURS=${LIMIT_HOURS:-8}
if [ -z "${INSIDE:-}" ]; then
  # Whatever happens, nothing of this is running after the limit.
  export INSIDE=1 BEGAN=$(date +%s)
  exec timeout --kill-after=180 "${LIMIT_HOURS}h" "$KIT/run.sh" "$WORK"
fi
exec > >(tee -a "$WORK/log.txt") 2>&1
UNTIL=$(python3 -c "print(int($BEGAN + $LIMIT_HOURS * 3600 - ${FINISH:-1200}))")   # 20 minutes to finish in
say() { echo "== $(date -u +%H:%M:%S) $*"; }
BESIDE=()
trap 'for p in "${BESIDE[@]}"; do kill "$p" 2>/dev/null || true; done' EXIT

# Variants, in the order they are worth paying for: name, hours, settings.
# "plain" is "wide" without SSL-HWD: beside the weights "wide" had after as long,
# it says what those words brought.
VARIANTS=${VARIANTS:-"wide near plain sure"}
declare -A HOURS=([wide]=2 [near]=1.5 [plain]=0.67 [sure]=1.25)
declare -A SET=(
  [wide]="--rate 4e-4"
  [near]="--rate 1.5e-4"
  [plain]="--rate 4e-4 --mix phrase=0.24,real=0.26,words=0.12,hand=0.06,amount=0.04,till=0.28"
  [sure]="--rate 4e-4 --doubt 0.05 --anchor 4 --mix joined=0.32,phrase=0.08,real=0.13,words=0.05,hand=0.04,amount=0.04,till=0.34")

say "machine"
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
CORES=${CORES:-$(nproc)}; FREE=$(df -BG --output=avail "$WORK" | tail -1 | tr -dc 0-9)
MEMORY=$(awk '/MemAvailable/ {print int($2 / 1048576)}' /proc/meminfo)
echo "$CORES cores, $MEMORY GB of memory, $FREE GB of disk, $(python3 -V)"
python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' || { echo "needs Python 3.11"; exit 1; }
if [ -z "${DRY:-}" ] && [ ! -e "$WORK/raw/hands.zip" ] && [ "$FREE" -lt "${NEED_GB:-36}" ]; then echo "too little disk"; exit 1; fi

if [ ! -e "$WORK/.installed" ]; then
  say "install"
  if ! command -v git >/dev/null || ! python3 -c 'import ensurepip, venv' 2>/dev/null; then
    apt-get update -qq && apt-get install -y -qq git python3-venv python3-pip >/dev/null
  fi
  python3 -m venv --system-site-packages "$WORK/venv"
  PIP="$WORK/venv/bin/pip install -q --no-cache-dir --timeout 30 --retries 5"
  # An image that brings a PyTorch that sees the card saves 3 GB.
  python3 -c 'import torch, sys; sys.exit(not (torch.cuda.is_available() and tuple(map(int, torch.__version__.split(".")[:2])) >= (2, 8)))' 2>/dev/null ||
    $PIP torch==2.14.1 --index-url https://download.pytorch.org/whl/cu126
  $PIP "numpy>=2" Pillow pyarrow==27.0.0 safetensors transformers==5.27.1 onnx==1.24.0 onnxruntime==1.32.0
  touch "$WORK/.installed"
fi
PY=${PY:-"$WORK/venv/bin/python"}
export PYTHONUNBUFFERED=1 OMP_NUM_THREADS=1 PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True

if [ -z "${DRY:-}" ]; then
  $PY -I "$KIT/fetch.py" "$WORK" hands & HANDS=$!; BESIDE+=($HANDS)
  $PY -I "$KIT/fetch.py" "$WORK" gnhk scads aida cross german & REST=$!; BESIDE+=($REST)
fi
$PY -I "$KIT/fetch.py" "$WORK" small_rec config preproc fonts
[ -e "$WORK/names.json" ] || cp "$KIT/names.json" "$WORK/names.json"

CARD=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | head -1)
AREA=${AREA:-$((CARD > 20000 ? 80000 : CARD > 10000 ? 40000 : 10000))}
WORKERS=${WORKERS:-$((CORES > 4 ? CORES - 1 : 2))}; [ "$WORKERS" -gt 20 ] && WORKERS=20
COMMON=(--area "$AREA" --workers "$WORKERS" --until "$UNTIL")

if [ ! -e "$WORK/.dry" ]; then
  say "dry run"
  rm -rf "$WORK/dry"; mkdir -p "$WORK/dry/pack"
  ln -s "$WORK/raw" "$WORK/fonts" "$WORK/names.json" "$WORK/dry/"
  $PY "$KIT/train.py" "$WORK/dry" dry --hours 0.017 --every 0.5 --warm 50 --mix hand=0.5,amount=0.2,till=0.3 "${COMMON[@]}"
  $PY "$KIT/finish.py" "$WORK/dry" "$WORK/dry/out" dry --shares 0.6
  rm -rf "$WORK/dry"
  touch "$WORK/.dry"
fi
say "dry run passed"
[ -n "${DRY:-}" ] && exit 0

if [ ! -e "$WORK/.packed" ]; then
  wait "$REST"
  say "pack"
  $PY -I "$KIT/pack.py" "$WORK" & PACK=$!; BESIDE+=($PACK)
  wait "$HANDS"
fi
WORDS=
if [ ! -e "$WORK/pack/hands.done" ]; then
  $PY "$KIT/hands.py" "$WORK" --jobs "$CORES" --each "${EACH:-1500}" & WORDS=$!; BESIDE+=($WORDS)
fi
if [ ! -e "$WORK/.packed" ]; then
  wait "$PACK"
  touch "$WORK/.packed"
fi
# The first parts are enough to begin; the training takes the others in as they come.
until [ -e "$WORK/pack/train-hands-001.json" ] || [ -e "$WORK/pack/hands.done" ]; do
  kill -0 "$WORDS" || { echo "the words did not get packed"; exit 1; }
  sleep 1
done

for name in $VARIANTS; do
  [ -e "$WORK/runs/$name/done" ] && continue
  if [ "$(date +%s)" -gt $((UNTIL - ${LEAST:-900})) ]; then say "no time for $name"; continue; fi
  say "train $name"
  # Once more if it falls over: it goes on from its last save.
  for try in 1 2; do
    # shellcheck disable=SC2086
    $PY "$KIT/train.py" "$WORK" "$name" --hours "${EACH_HOURS:-${HOURS[$name]}}" --every "${EVERY:-20}" --anchor 3 --warm "${WARM:-1000}" "${COMMON[@]}" ${SET[$name]} && break
    [ "$try" = 2 ] && say "$name failed twice" && continue 2
  done
  touch "$WORK/runs/$name/done"
  # Something to copy back after every variant, should the machine go away.
  $PY "$KIT/finish.py" "$WORK" "$WORK/out" "$name"
  cp "$WORK/log.txt" "$WORK/out/"; tar -C "$WORK" -cf "$WORK/result.part" out && mv "$WORK/result.part" "$WORK/result.tar"
done
say "done: copy back $WORK/result.tar ($(du -h "$WORK/result.tar" | cut -f1)), then destroy the machine"
