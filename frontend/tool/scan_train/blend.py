"""A reader part way between two of the same shape: every weight averaged.

    python -I blend.py PUBLISHED.onnx TRAINED.onnx SHARE OUT.onnx

A short training run learns handwriting and forgets some print. The average
keeps most of both, which neither of the two does (README.md).
"""
import sys


def blend(published: str, trained: str, share: float, out: str) -> None:
    import numpy as np
    import onnx
    from onnx import numpy_helper

    def weights(model):
        """In the order the graph uses them: exporters name them differently."""
        by_name = {tensor.name: tensor for tensor in model.graph.initializer}
        seen = []
        for node in model.graph.node:
            for name in node.input:
                if name in by_name and name not in seen:
                    seen.append(name)
        return [by_name[name] for name in seen]

    model, other = onnx.load(published), onnx.load(trained)
    ours, theirs = weights(model), weights(other)
    if len(ours) != len(theirs):
        raise SystemExit("not the same network")
    for mine, new in zip(ours, theirs):
        a, b = numpy_helper.to_array(mine), numpy_helper.to_array(new)
        if a.shape != b.shape:
            raise SystemExit(f"not the same network: {mine.name}")
        if a.dtype == np.float32:
            mine.CopyFrom(numpy_helper.from_array(((1 - share) * a + share * b).astype(np.float32), mine.name))
    onnx.save(model, out)


if __name__ == "__main__":
    blend(sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4])
