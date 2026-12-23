#!/usr/bin/env python3
"""Make the one scanner's models (assets/models/scan/, committed).

    pip install onnx onnxruntime numpy pyyaml
    python tool/make_scan_models.py OUT_DIR [--recognizer TRAINED.onnx [--share 0.6]]

Downloads PP-OCRv6 from Hugging Face at a fixed revision (Apache 2.0): the tiny
detector finds the lines of print, the small one those of a handwritten list,
and the small recogniser reads them. They get smaller without changing what
they read:

- the recogniser knows 18,708 characters, 18,000 of them Chinese, Japanese and
  so on. Only the classes the app ever decodes (Latin script, digits, signs:
  PpOcrProcessor.latinClasses) are kept in its last layer: 21.2 -> 12.3 MB;
- each weight is stored in one byte (tool/scan_train/shrink.py): a quarter.

--recognizer takes one we trained further (tool/scan_train/, whose export.py
already writes the Latin classes only) and averages it with the published one,
--share of it (1 takes it alone). OUT_DIR gets detector.onnx,
list_detector.onnx, recognizer.onnx and characters.json; the word file beside
them is made by tool/scan_train/words.py.
"""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "scan_train"))
from blend import blend  # noqa: E402
from shrink import shrink  # noqa: E402

HUB = "https://huggingface.co/PaddlePaddle/{repo}/resolve/{revision}/{name}"
DETECTOR = ("PP-OCRv6_tiny_det_onnx", "2ba1506c0380b8f0b03dd142459aac66d4421f6c")
LIST_DETECTOR = ("PP-OCRv6_small_det_onnx", "28fe5895c24fd108c19eb3e8479f4ab385fbfc62")
RECOGNIZER = ("PP-OCRv6_small_rec_onnx", "b8f84f0b80c529de40b4fbb3544b84fa7233a513")


def fetch(source: tuple[str, str], name: str, dest: Path) -> Path:
    url = HUB.format(repo=source[0], revision=source[1], name=name)
    request = urllib.request.Request(url, headers={"User-Agent": "research-script/1.0"})
    with urllib.request.urlopen(request, timeout=300) as response:
        dest.write_bytes(response.read())
    return dest


def is_latin(character: str) -> bool:
    """PpOcrProcessor._isLatinCharacter."""
    if len(character) != 1:
        return False
    c = ord(character)
    return (
        0x20 <= c <= 0x7E
        or 0xA0 <= c <= 0x24F
        or 0x1E00 <= c <= 0x1EFF
        or 0x2010 <= c <= 0x2027
        or c == 0x20AC
    )


def prune(source: Path, characters: list[str], dest: Path) -> list[str]:
    """Drops every output class but the blank, Latin characters and the space."""
    import numpy as np
    import onnx
    from onnx import numpy_helper

    model = onnx.load(str(source))
    classes = len(characters) + 2
    keep = [0, *(i + 1 for i, c in enumerate(characters) if is_latin(c)), classes - 1]

    def cut(tensor) -> None:
        values = numpy_helper.to_array(tensor)
        axis = values.shape.index(classes)
        tensor.CopyFrom(numpy_helper.from_array(np.take(values, keep, axis=axis), tensor.name))

    for tensor in model.graph.initializer:
        if classes in tensor.dims:
            cut(tensor)
    for node in model.graph.node:
        if node.op_type != "Constant":
            continue
        for attribute in node.attribute:
            if attribute.name == "value" and classes in attribute.t.dims:
                cut(attribute.t)
    for output in model.graph.output:
        for side in output.type.tensor_type.shape.dim:
            if side.dim_value == classes:
                side.dim_value = len(keep)
    del model.graph.value_info[:]
    onnx.checker.check_model(model)
    onnx.save(model, str(dest))
    return [characters[i - 1] for i in keep[1:-1]]


def split_stem(path: Path) -> None:
    """The finder's first step lays two half-size maps side by side and runs one
    convolution over both: on a whole page 180 MB held at once, more than any
    other step. The same sum in two convolutions needs a third less."""
    import numpy as np
    import onnx
    from onnx import helper, numpy_helper

    model = onnx.load(str(path))
    graph = model.graph
    made = {name: node for node in graph.node for name in node.output}
    stored = {tensor.name: tensor for tensor in graph.initializer}
    join = next(node for node in graph.node if node.op_type == "Concat")
    conv = next(node for node in graph.node if join.output[0] in node.input)
    scaled = made[conv.input[1]]
    cast = made[scaled.input[0]]
    weight = stored[cast.input[0]]
    values = numpy_helper.to_array(weight)
    half = values.shape[1] // 2
    assert len(join.input) == 2 and conv.op_type == "Conv" and values.shape[1] == 2 * half
    options = {a.name: helper.get_attribute_value(a) for a in conv.attribute}
    parts = []
    for i, source in enumerate(join.input):
        name = f"{weight.name}_{i}"
        # A copy, so each file holds its own bytes in order.
        piece = np.ascontiguousarray(values[:, i * half:(i + 1) * half])
        graph.initializer.append(numpy_helper.from_array(piece, name))
        parts.append([
            helper.make_node("Cast", [name], [f"{name}_f"], to=onnx.TensorProto.FLOAT),
            helper.make_node("Mul", [f"{name}_f", scaled.input[1]], [f"{name}_w"]),
            helper.make_node(
                "Conv", [source, f"{name}_w", *(conv.input[2:] if i else [])], [f"{name}_sum"], **options),
        ])
    add = helper.make_node("Add", [parts[0][-1].output[0], parts[1][-1].output[0]], [conv.output[0]])
    pool = made[join.input[0]]
    nodes = []
    for node in graph.node:
        if node is cast or node is scaled or node is join:
            continue
        if node is conv:
            nodes += [*parts[1], add]
            continue
        if node is pool:
            continue
        nodes.append(node)
        # The small map is dealt with before the other one is made.
        if node.output[0] == pool.input[0]:
            nodes += [pool, *parts[0]]
    graph.initializer.remove(weight)
    kept = [onnx.NodeProto.FromString(node.SerializeToString()) for node in nodes]
    del graph.node[:]
    graph.node.extend(kept)
    onnx.checker.check_model(model)
    onnx.save(model, str(path))


def main() -> int:
    import yaml

    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("out", type=Path)
    parser.add_argument("--recognizer", type=Path)
    parser.add_argument("--share", type=float, default=0.6)
    args = parser.parse_args()
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as folder:
        work = Path(folder)
        for source, name in ((DETECTOR, "detector.onnx"), (LIST_DETECTOR, "list_detector.onnx")):
            shrink(str(fetch(source, "inference.onnx", work / name)), str(out / name))
            split_stem(out / name)
        recognizer = fetch(RECOGNIZER, "inference.onnx", work / "rec.onnx")
        config = fetch(RECOGNIZER, "inference.yml", work / "rec.yml")
        settings = yaml.safe_load(config.read_text(encoding="utf-8"))
        characters = [str(c) for c in settings["PostProcess"]["character_dict"]]
        kept = prune(recognizer, characters, work / "pruned.onnx")
        reader = work / "pruned.onnx"
        if args.recognizer:
            blend(str(reader), str(args.recognizer), args.share, str(work / "blended.onnx"))
            reader = work / "blended.onnx"
        shrink(str(reader), str(out / "recognizer.onnx"))
        (out / "characters.json").write_text(
            json.dumps(kept, ensure_ascii=False), encoding="utf-8")
    for name in ("detector.onnx", "list_detector.onnx", "recognizer.onnx", "characters.json"):
        print(f"{name}: {(out / name).stat().st_size:,} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
