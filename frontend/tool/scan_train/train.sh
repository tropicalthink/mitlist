#!/bin/bash
# Train the scanner's reader on one rented Linux machine with an NVIDIA card.
#
#   ./train.sh WORK [--tiny] [--with-receipts]
#
# Run it again after the machine disappeared: finished steps are skipped and
# training goes on from its last epoch, as long as WORK is on a disk that stays
# (or was copied back). --tiny runs every step on a few hundred drawn lines on
# the processor, to prove the kit before any hours are paid for.
set -euo pipefail
cd "$(dirname "$0")"; KIT=$PWD
WORK=$1; shift
TINY=; RECEIPTS=
for a in "$@"; do case $a in --tiny) TINY=--tiny;; --with-receipts) RECEIPTS=1;; *) echo "unknown $a"; exit 64;; esac; done
mkdir -p "$WORK/raw"; WORK=$(cd "$WORK" && pwd)
exec > >(tee -a "$WORK/log.txt") 2>&1
step() { [ -e "$WORK/.done-$1" ] && return 1; echo "== $1 $(date -u +%H:%M:%S)"; }
finished() { touch "$WORK/.done-$1"; }
PADDLE=3.3.1; OCR=v3.8.0
PYTHON=${PYTHON:-python3}   # 3.11 or 3.12: paddle2onnx has nothing newer
"$PYTHON" -c 'import sys; sys.exit(not (3, 11) <= sys.version_info[:2] <= (3, 12))' ||
  { echo "needs Python 3.11 or 3.12 (PYTHON=...)"; exit 1; }
export PADDLE_PDX_DISABLE_MODEL_SOURCE_CHECK=1

if step setup; then
  "$PYTHON" -m venv "$WORK/venv"
  PIP="$WORK/venv/bin/pip install --no-cache-dir -q"
  if [ -n "$TINY" ]; then $PIP paddlepaddle==$PADDLE
  else $PIP paddlepaddle-gpu==$PADDLE -i https://www.paddlepaddle.org.cn/packages/stable/cu126/; fi
  if [ ! -d "$WORK/PaddleOCR" ]; then
    git clone -q --depth 1 --filter=blob:none --sparse -b $OCR https://github.com/PaddlePaddle/PaddleOCR "$WORK/PaddleOCR"
    git -C "$WORK/PaddleOCR" sparse-checkout set ppocr tools configs/rec/PP-OCRv6
  fi
  # Headless: a rented machine has no screen libraries.
  $PIP numpy Pillow pyyaml requests tqdm shapely scikit-image pyclipper lmdb rapidfuzz \
    opencv-python-headless albumentations packaging paddle2onnx==2.1.0 onnxruntime
  curl -fsSL -o "$WORK/raw/small_rec.pdparams" \
    https://paddle-model-ecology.bj.bcebos.com/paddlex/official_pretrained_model/PP-OCRv6_small_rec_pretrained.pdparams
  finished setup
fi
PY="$WORK/venv/bin/python"

if step data; then $PY data.py "$WORK" $TINY; finished data; fi
if [ -n "$RECEIPTS" ] && step receipts; then
  # Apart from Paddle: the two want different CUDA libraries.
  "$PYTHON" -m venv "$WORK/venv-vl"
  "$WORK/venv-vl/bin/pip" install --no-cache-dir -q "transformers[torch,vision]==5.25.0" Pillow
  "$WORK/venv-vl/bin/python" receipts.py check "$WORK" ${SECOND_LOOK:+--second-look $SECOND_LOOK}
  "$WORK/venv-vl/bin/python" receipts.py label "$WORK" "${RECEIPT_COUNT:-3000}" ${SECOND_LOOK:+--second-look $SECOND_LOOK}
  finished receipts
fi
if step weights; then $PY weights.py "$WORK"; finished weights; fi

BATCH=${BATCH:-128}; GPU=True; WORKERS=${WORKERS:-8}
[ -n "$TINY" ] && { BATCH=16; GPU=False; WORKERS=0; }
EPOCHS=${EPOCHS:-$([ -n "$TINY" ] && echo 1 || echo 20)}
OUT="$WORK/out"
SET=(Global.use_gpu=$GPU Global.distributed=False Global.epoch_num=$EPOCHS
  Global.character_dict_path="$WORK/weights/characters.txt" Global.save_model_dir="$OUT"
  Global.max_text_length=60 Global.save_epoch_step=5 "Global.eval_batch_step=[0,2000]"
  Optimizer.lr.learning_rate=0.0001 Optimizer.lr.warmup_epoch=1
  Train.dataset.data_dir="$WORK/data" "Train.dataset.label_file_list=['$WORK/data/train.txt']"
  Train.sampler.first_bs=$BATCH Train.loader.batch_size_per_card=$BATCH Train.loader.num_workers=$WORKERS
  Eval.dataset.data_dir="$WORK/data" "Eval.dataset.label_file_list=['$WORK/data/val.txt']"
  Eval.loader.batch_size_per_card=$BATCH Eval.loader.num_workers=$WORKERS)
CFG=configs/rec/PP-OCRv6/PP-OCRv6_small_rec.yml
if step train; then
  if [ -e "$OUT/latest.pdparams" ]; then START=Global.checkpoints="$OUT/latest"
  else START=Global.pretrained_model="$WORK/weights/start"; fi
  (cd "$WORK/PaddleOCR" && $PY tools/train.py -c $CFG -o "$START" "${SET[@]}")
  finished train
fi

if step export; then
  BEST="$OUT/best_accuracy"; [ -e "$BEST.pdparams" ] || BEST="$OUT/latest"
  (cd "$WORK/PaddleOCR" && $PY tools/export_model.py -c $CFG -o Global.pretrained_model="$BEST" \
    Global.save_inference_dir="$WORK/export" "${SET[@]}")
  "$WORK/venv/bin/paddle2onnx" --model_dir "$WORK/export" --model_filename inference.json \
    --params_filename inference.pdiparams --save_file "$WORK/reader.onnx" --opset_version 14
  $PY -c "import sys; from onnxruntime.quantization import quantize_dynamic, QuantType
quantize_dynamic(sys.argv[1], sys.argv[2], weight_type=QuantType.QUInt8)" "$WORK/reader.onnx" "$WORK/reader.int8.onnx"
  finished export
fi
for m in reader reader.int8; do $PY evaluate.py "$WORK" "$WORK/$m.onnx"; done
tar -C "$WORK" -czf "$WORK/result.tar.gz" reader.onnx reader.int8.onnx weights/characters.txt log.txt
echo "copy back: $WORK/result.tar.gz"
