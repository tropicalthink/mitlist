#!/usr/bin/env python3
"""Store the PP-OCRv6 ONNX weights as float16 and prove the scanner reads the same.

The fp32 graphs are ~82 MB, most of the Android download. This rewrites every
large float32 weight as a float16 initializer followed by a Cast back to
float32. ONNX Runtime folds those casts into float32 constants when the session
is created (the app uses GraphOptimizationLevel.ortEnableAll), so inference
still runs in float32; only the weights lose precision, to fp16 rounding.

    pip install onnx onnxruntime numpy pillow scipy
    python tool/compact_ocr_models.py convert IN.onnx OUT.onnx
    python tool/compact_ocr_models.py verify --det-old A --det-new B \
        --rec-old C --rec-new D --characters CHARS.json IMAGE...

verify runs the old and the new pair on each image (detector, then the
recogniser on every line the old detector finds) and prints how many decoded
lines differ and, given --manifest, each pair's character error rate on the
manifest's gold lines. Exit status 1 when any line differs.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

MIN_ELEMENTS = 1024  # small tensors (biases, norms) stay float32
FP16_MAX = 65504.0


def convert(src: Path, dst: Path) -> None:
    import onnx
    from onnx import TensorProto, helper, numpy_helper

    model = onnx.load(str(src))
    graph = model.graph
    for node in graph.node:
        for attr in node.attribute:
            if attr.type in (onnx.AttributeProto.GRAPH, onnx.AttributeProto.GRAPHS):
                raise SystemExit(f"{src}: subgraphs are not handled ({node.op_type})")
    casts = []
    kept = []
    converted = 0
    for init in graph.initializer:
        if init.data_type != TensorProto.FLOAT:
            kept.append(init)
            continue
        weights = numpy_helper.to_array(init)
        if weights.size < MIN_ELEMENTS or np.abs(weights).max(initial=0) > FP16_MAX:
            kept.append(init)
            continue
        half = numpy_helper.from_array(weights.astype(np.float16), init.name + "__fp16")
        kept.append(half)
        casts.append(helper.make_node("Cast", [half.name], [init.name], to=TensorProto.FLOAT,
                                      name=init.name + "__cast"))
        converted += 1
    del graph.initializer[:]
    graph.initializer.extend(kept)
    nodes = casts + list(graph.node)
    del graph.node[:]
    graph.node.extend(nodes)
    onnx.checker.check_model(model)
    onnx.save(model, str(dst))
    print(f"{src.name}: {converted} weights to float16, {src.stat().st_size} -> {dst.stat().st_size} bytes")


def _session(path: Path):
    import onnxruntime as ort

    options = ort.SessionOptions()
    options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
    options.intra_op_num_threads = 4
    return ort.InferenceSession(str(path), options, providers=["CPUExecutionProvider"])


def _det_input(image) -> np.ndarray:
    # DetResizeForTest-style: longest side at most 960, both sides multiples of 32.
    width, height = image.size
    scale = min(1.0, 960 / max(width, height))
    w = max(32, int(round(width * scale / 32)) * 32)
    h = max(32, int(round(height * scale / 32)) * 32)
    pixels = np.asarray(image.resize((w, h)), dtype=np.float32)[:, :, ::-1] / 255.0  # BGR
    pixels = (pixels - [0.485, 0.456, 0.406]) / [0.229, 0.224, 0.225]
    return pixels.transpose(2, 0, 1)[None].astype(np.float32)


def _lines(prob: np.ndarray, image, det_shape) -> list:
    from scipy import ndimage

    labels, count = ndimage.label(prob > 0.2)
    sx = image.size[0] / det_shape[1]
    sy = image.size[1] / det_shape[0]
    crops = []
    for region in ndimage.find_objects(labels):
        ys, xs = region
        if (ys.stop - ys.start) < 4 or (xs.stop - xs.start) < 4:
            continue
        pad = int((ys.stop - ys.start) * 0.4)  # roughly the 1.4 unclip ratio
        box = (max(0, int((xs.start - pad) * sx)), max(0, int((ys.start - pad) * sy)),
               min(image.size[0], int((xs.stop + pad) * sx)), min(image.size[1], int((ys.stop + pad) * sy)))
        crops.append(image.crop(box))
    return crops


def _rec_input(crop) -> np.ndarray:
    width, height = crop.size
    w = max(16, min(3200, int(round(48 * width / max(1, height)))))
    pixels = np.asarray(crop.resize((w, 48)), dtype=np.float32)[:, :, ::-1] / 255.0
    pixels = (pixels - 0.5) / 0.5
    return pixels.transpose(2, 0, 1)[None].astype(np.float32)


def _decode(logits: np.ndarray, characters: list, allowed: np.ndarray | None) -> str:
    scores = logits[0]
    if allowed is not None:
        scores = np.where(allowed[None, :], scores, -np.inf)
    best = scores.argmax(axis=-1)
    out, previous = [], -1
    for index in best:
        if index != previous and index != 0 and index - 1 < len(characters):
            out.append(characters[index - 1])
        previous = index
    return "".join(out)


def _edit_distance(left: str, right: str) -> int:
    previous = list(range(len(right) + 1))
    for i, a in enumerate(left, start=1):
        current = [i]
        for j, b in enumerate(right, start=1):
            current.append(min(current[-1] + 1, previous[j] + 1, previous[j - 1] + (a != b)))
        previous = current
    return previous[-1]


def _gold_cer(gold: list, read: list) -> float:
    """Mean over gold lines of the character error rate against the closest line read."""
    norm = lambda s: " ".join(s.casefold().split())
    read = [norm(r) for r in read] or [""]
    errors = [min(_edit_distance(norm(g), r) for r in read) / max(1, len(norm(g))) for g in gold]
    return sum(errors) / max(1, len(errors))


def verify(args) -> int:
    from PIL import Image

    characters = json.loads(Path(args.characters).read_text()) + [" "]  # Paddle appends the space class
    allowed = None
    det_old, det_new = _session(args.det_old), _session(args.det_new)
    rec_old, rec_new = _session(args.rec_old), _session(args.rec_new)
    lines = differ = latin_differ = 0
    det_diff = rec_diff = 0.0
    gold = {}
    for manifest in args.manifest or []:
        for sample in json.loads(manifest.read_text())["samples"]:
            gold[Path(sample["filename"]).name] = [line["text"] for line in sample["lines"] if line.get("text")]
    cer_old, cer_new = [], []
    for path in args.images:
        image = Image.open(path).convert("RGB")
        read_old, read_new = [], []
        tensor = _det_input(image)
        name = det_old.get_inputs()[0].name
        prob_old = det_old.run(None, {name: tensor})[0][0, 0]
        prob_new = det_new.run(None, {name: tensor})[0][0, 0]
        det_diff = max(det_diff, float(np.abs(prob_old - prob_new).max()))
        for crop in _lines(prob_old, image, prob_old.shape):
            tensor = _rec_input(crop)
            name = rec_old.get_inputs()[0].name
            old = rec_old.run(None, {name: tensor})[0]
            new = rec_new.run(None, {name: tensor})[0]
            if allowed is None:  # blank, then Latin-script classes, as the app restricts lists
                allowed = np.array([True] + [all(ord(c) < 0x250 for c in ch) for ch in characters]
                                   + [False] * (old.shape[-1] - 1 - len(characters)))
            rec_diff = max(rec_diff, float(np.abs(old - new).max()))
            lines += 1
            if _decode(old, characters, None) != _decode(new, characters, None):
                differ += 1
            text_old, text_new = _decode(old, characters, allowed), _decode(new, characters, allowed)
            read_old.append(text_old)
            read_new.append(text_new)
            if text_old != text_new:
                latin_differ += 1
                print(f"{path.name}: {text_old!r} -> {text_new!r}", file=sys.stderr)
        if path.name in gold:
            cer_old.append(_gold_cer(gold[path.name], read_old))
            cer_new.append(_gold_cer(gold[path.name], read_new))
    print(json.dumps({"images": len(args.images), "lines": lines, "lines_differ": differ,
                      "lines_differ_latin": latin_differ, "det_max_abs_diff": det_diff,
                      "rec_max_abs_diff": rec_diff, "gold_images": len(cer_old),
                      "gold_cer_old": sum(cer_old) / max(1, len(cer_old)),
                      "gold_cer_new": sum(cer_new) / max(1, len(cer_new))}))
    return 1 if differ or latin_differ else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    sub = parser.add_subparsers(dest="command", required=True)
    c = sub.add_parser("convert")
    c.add_argument("src", type=Path)
    c.add_argument("dst", type=Path)
    v = sub.add_parser("verify")
    for flag in ("--det-old", "--det-new", "--rec-old", "--rec-new", "--characters"):
        v.add_argument(flag, type=Path, required=True)
    v.add_argument("--manifest", type=Path, action="append",
                   help="ocr_eval manifest(s): also report each pair's error rate on their gold lines")
    v.add_argument("images", type=Path, nargs="+")
    args = parser.parse_args()
    if args.command == "convert":
        convert(args.src, args.dst)
        return 0
    return verify(args)


if __name__ == "__main__":
    sys.exit(main())
