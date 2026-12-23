#!/usr/bin/env python3
"""Turns the weights of trainings into files the scoring tool reads.

    python finish.py WORK OUT NAME [NAME ...] [--shares 0.4 0.6 0.8]

For each training the best, the last and up to four weights on the way; the
best and the last also averaged with the published ones, the share being the
trained part's (blend.py does that for any other file here). Writes
OUT/NAME-WHEN[-SHARE].onnx, OUT/published.onnx and the logs, and checks that
every file answers as the weights did.
"""

import argparse
import shutil
import sys
import warnings
from pathlib import Path

import numpy as np
import torch

from export import Shipped
from train import Reader


warnings.filterwarnings("ignore")  # The exporter's remarks; the answers are compared below.


def put(reader, out: Path) -> None:
    import onnxruntime

    model = Shipped(reader, 1.0).eval()
    x = torch.randn(1, 3, 48, 320)
    torch.onnx.export(model, (x,), str(out), input_names=["x"], output_names=["y"], opset_version=14,
                      dynamic_axes={"x": {0: "n", 3: "w"}, "y": {0: "n", 1: "t"}}, dynamo=False)
    session = onnxruntime.InferenceSession(str(out), providers=["CPUExecutionProvider"])
    for width in (48, 616):
        x = torch.randn(1, 3, 48, width)
        with torch.no_grad():
            apart = float(np.abs(session.run(None, {"x": x.numpy()})[0] - model(x).numpy()).max())
        if apart > 1e-3:
            raise SystemExit(f"{out.name} answers differently: {apart}")
    print(out.name, flush=True)


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("work", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("names", nargs="+")
    p.add_argument("--shares", type=float, nargs="*", default=[0.4, 0.6, 0.8])
    a = p.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    reader = Reader(a.work)
    published = {k: v.clone() for k, v in reader.state_dict().items()}
    if not (a.out / "published.onnx").exists():
        put(reader, a.out / "published.onnx")
    for name in a.names:
        run = a.work / "runs" / name
        steps = sorted(run.glob("at-*.pt"))
        if not steps:
            print(f"{name}: nothing to finish")
            continue
        shutil.copy(run / "log.jsonl", a.out / f"{name}.jsonl")
        way = steps[:-1][::max(1, -(-(len(steps) - 1) // 4))]
        for when, path in [("best", run / "best.pt"), ("last", steps[-1]), *((p.stem, p) for p in way)]:
            trained = torch.load(path, map_location="cpu", weights_only=True)
            for share in (1.0, *(a.shares if when in ("best", "last") else ())):
                file = a.out / (f"{name}-{when}.onnx" if share == 1 else f"{name}-{when}-{share:g}.onnx")
                reader.load_state_dict({k: torch.lerp(v, trained[k], share) if v.dtype.is_floating_point else v
                                        for k, v in published.items()})
                put(reader, file)
    return 0


if __name__ == "__main__":
    sys.exit(main())
