#!/usr/bin/env python3
"""Stores a model's weights as one byte each.

    python shrink.py IN.onnx OUT.onnx

Every large weight becomes an int8 tensor, one scale per output channel, and a
Cast and a Mul that turn it back into floats. ONNX Runtime does that once while
it loads the model (constant folding, on by default, native and web alike), so
reading runs in the same float arithmetic at the same speed; only the file is a
quarter of the size. Prints how far the answers move on random input.
"""

import sys

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper

SMALLEST = 1024


def shrink(source: str, out: str) -> None:
    model = onnx.load(source)
    graph = model.graph
    use = {}
    for node in graph.node:
        for i, name in enumerate(node.input):
            use.setdefault(name, (node.op_type, i))
    kept, first = [], []
    saved = 0
    for tensor in graph.initializer:
        value = numpy_helper.to_array(tensor)
        if value.dtype != np.float32 or value.size < SMALLEST or value.ndim < 2:
            kept.append(tensor)
            continue
        op, _ = use.get(tensor.name, ("", 0))
        # Convolutions: one scale per filter; matrices: one per column.
        axis = 0 if op == "Conv" else 1 if op == "ConvTranspose" else value.ndim - 1
        others = tuple(i for i in range(value.ndim) if i != axis)
        scale = np.abs(value).max(axis=others, keepdims=True) / 127
        scale[scale == 0] = 1
        small = np.clip(np.rint(value / scale), -127, 127).astype(np.int8)
        name = tensor.name
        kept.append(numpy_helper.from_array(small, name + "__i8"))
        kept.append(numpy_helper.from_array(scale.astype(np.float32), name + "__scale"))
        first.append(helper.make_node("Cast", [name + "__i8"], [name + "__f"], to=TensorProto.FLOAT))
        first.append(helper.make_node("Mul", [name + "__f", name + "__scale"], [name]))
        saved += value.size
    del graph.initializer[:]
    graph.initializer.extend(kept)
    nodes = list(graph.node)
    del graph.node[:]
    graph.node.extend(first + nodes)
    del graph.value_info[:]
    onnx.checker.check_model(model)
    onnx.save(model, out)

    print(f"{out}: {saved} weights of one byte")


def compare(source: str, out: str) -> None:
    import onnxruntime as ort

    a = ort.InferenceSession(source, providers=["CPUExecutionProvider"])
    b = ort.InferenceSession(out, providers=["CPUExecutionProvider"])
    rng = np.random.default_rng(0)
    # The recogniser reads strips 48 high; a detector takes any multiple of 32.
    height = a.get_inputs()[0].shape[2]
    x = rng.uniform(-1, 1, (1, 3, height if isinstance(height, int) else 320, 320)).astype(np.float32)
    p, q = (s.run(None, {s.get_inputs()[0].name: x})[0] for s in (a, b))
    print(f"answers move by {np.abs(p - q).max():.4f} at most, {np.abs(p - q).mean():.6f} on average")


def main() -> int:
    source, out = sys.argv[1:3]
    shrink(source, out)
    compare(source, out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
