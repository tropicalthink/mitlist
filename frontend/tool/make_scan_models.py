#!/usr/bin/env python3
"""Make the one scanner's models from PaddlePaddle's published ones.

    pip install onnx numpy pyyaml
    python tool/make_scan_models.py OUT_DIR

Downloads PP-OCRv6 tiny (detector) and small (recogniser) from Hugging Face at
a fixed revision (Apache 2.0), and shrinks them without changing what they
read:

- the recogniser knows 18,708 characters, 18,000 of them Chinese, Japanese and
  so on. Only the classes the app ever decodes (Latin script, digits, signs:
  PpOcrProcessor.latinClasses) are kept in its last layer: 21.2 -> 12.3 MB;
- weights are stored as float16 (tool/compact_ocr_models.py): half of that.

OUT_DIR gets detector.onnx, recognizer.onnx and characters.json, the three
files of assets/models/scan/.
"""

from __future__ import annotations

import json
import sys
import tempfile
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import compact_ocr_models  # noqa: E402

HUB = "https://huggingface.co/PaddlePaddle/{repo}/resolve/{revision}/{name}"
DETECTOR = ("PP-OCRv6_tiny_det_onnx", "2ba1506c0380b8f0b03dd142459aac66d4421f6c")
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

    def shrink(tensor) -> None:
        values = numpy_helper.to_array(tensor)
        axis = values.shape.index(classes)
        tensor.CopyFrom(numpy_helper.from_array(np.take(values, keep, axis=axis), tensor.name))

    for tensor in model.graph.initializer:
        if classes in tensor.dims:
            shrink(tensor)
    for node in model.graph.node:
        if node.op_type != "Constant":
            continue
        for attribute in node.attribute:
            if attribute.name == "value" and classes in attribute.t.dims:
                shrink(attribute.t)
    for output in model.graph.output:
        for side in output.type.tensor_type.shape.dim:
            if side.dim_value == classes:
                side.dim_value = len(keep)
    del model.graph.value_info[:]
    onnx.checker.check_model(model)
    onnx.save(model, str(dest))
    return [characters[i - 1] for i in keep[1:-1]]


def main() -> int:
    import yaml

    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 64
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as folder:
        work = Path(folder)
        detector = fetch(DETECTOR, "inference.onnx", work / "det.onnx")
        compact_ocr_models.convert(detector, out / "detector.onnx")
        recognizer = fetch(RECOGNIZER, "inference.onnx", work / "rec.onnx")
        config = fetch(RECOGNIZER, "inference.yml", work / "rec.yml")
        settings = yaml.safe_load(config.read_text(encoding="utf-8"))
        characters = [str(c) for c in settings["PostProcess"]["character_dict"]]
        kept = prune(recognizer, characters, work / "pruned.onnx")
        compact_ocr_models.convert(work / "pruned.onnx", out / "recognizer.onnx")
        (out / "characters.json").write_text(
            json.dumps(kept, ensure_ascii=False), encoding="utf-8")
    for name in ("detector.onnx", "recognizer.onnx", "characters.json"):
        print(f"{name}: {(out / name).stat().st_size:,} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
