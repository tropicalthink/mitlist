#!/usr/bin/env python3
"""Turns trained weights into the file the app loads.

    python export.py WORK WEIGHTS.pt OUT.onnx [--heat 1.0]

One line in ("x": 1, 3, 48, width), a probability per step and letter out.
tool/make_scan_models.py then makes it small.
"""

import argparse
import sys
from pathlib import Path

import numpy as np
import torch

from train import Reader


class Shipped(torch.nn.Module):
    def __init__(self, reader, heat):
        super().__init__()
        self.reader, self.heat = reader, heat

    def forward(self, x):
        return torch.softmax(self.reader(x) / self.heat, -1)


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("work", type=Path)
    p.add_argument("weights", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("--heat", type=float, default=1.0)
    a = p.parse_args()
    reader = Reader(a.work)
    if a.weights.name != "published":
        reader.load_state_dict(torch.load(a.weights, map_location="cpu", weights_only=True))
    model = Shipped(reader, a.heat).eval()
    x = torch.randn(1, 3, 48, 320)
    torch.onnx.export(model, (x,), str(a.out), input_names=["x"], output_names=["y"], opset_version=14,
                      dynamic_axes={"x": {0: "n", 3: "w"}, "y": {0: "n", 1: "t"}}, dynamo=False)
    import onnxruntime

    session = onnxruntime.InferenceSession(str(a.out), providers=["CPUExecutionProvider"])
    for width in (48, 320, 616, 1120):
        x = torch.randn(1, 3, 48, width)
        with torch.no_grad():
            want = model(x).numpy()
        got = session.run(None, {"x": x.numpy()})[0]
        print(width, got.shape, "apart at most", float(np.abs(got - want).max()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
