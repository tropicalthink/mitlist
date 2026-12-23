#!/usr/bin/env python3
"""Teaches the published PP-OCRv6 small reader (Apache 2.0) handwriting.

    python train.py WORK NAME [--hours 1.5] [--area 14000] [--rate 3e-4] ...

Run it again with the same NAME and it goes on where it stopped. See README.md.
"""

import argparse
import json
import math
import os
import random
import signal
import sys
import time
from pathlib import Path

import numpy as np
import torch
import torch.nn.functional as F

import lines as L

HERE = Path(__file__).resolve().parent


class Reader(torch.nn.Module):
    """The published reader with only the letters the app reads, giving logits."""

    def __init__(self, work: Path) -> None:
        super().__init__()
        from safetensors.torch import load_file
        from transformers import PPOCRV6SmallRecConfig, PPOCRV6SmallRecForTextRecognition

        config = PPOCRV6SmallRecConfig(**json.loads((work / "raw/config.json").read_text()))
        every = json.loads((work / "raw/preprocessor_config.json").read_text(encoding="utf-8"))["character_list"]
        kept = json.loads((HERE / "characters.json").read_text(encoding="utf-8"))
        weights = load_file(work / "raw/small_rec.safetensors")
        size = weights["head.head.weight"].shape[0]
        if every[-1] != " ":
            every = every + [" "]
        if every[0] != "blank" and len(every) + 1 == size:
            every = ["blank", *every]
        assert len(every) == size, (len(every), size)
        at = {c: i for i, c in enumerate(every)}
        rows = torch.tensor([0, *(at[c] for c in kept), size - 1])
        for name in ("head.head.weight", "head.head.bias"):
            weights[name] = weights[name][rows]
        config.head_out_channels = len(rows)
        net = PPOCRV6SmallRecForTextRecognition(config)
        missing, extra = net.load_state_dict(weights, strict=False)
        assert not extra and all("num_batches" in m for m in missing), (missing, extra)
        self.net = net

    def forward(self, x):
        head = self.net.head
        seen = self.net.model(x).last_hidden_state
        return head.head(head.encoder(seen).last_hidden_state)


def training(model):
    """Ready to learn, with every running average left as published: batches are too small to
    measure their own, and without it this card does 59 lines a second instead of 25."""
    model.train()
    for part in model.modules():
        if isinstance(part, torch.nn.modules.batchnorm._BatchNorm):
            part.eval()


def to_input(x, device):
    return torch.as_tensor(x).to(device, non_blocking=True).permute(0, 3, 1, 2).float().div_(127.5).sub_(1)


class Stream(torch.utils.data.IterableDataset):
    def __init__(self, work, mix, area, seed):
        self.args = (work, mix, area, seed)

    def __iter__(self):
        work, mix, area, seed = self.args
        info = torch.utils.data.get_worker_info()
        rng = random.Random(seed * 1000 + (info.id if info else 0))
        maker = L.Lines(work, mix)
        while True:
            batches = L.batched([maker.ready(rng) for _ in range(224)], area)
            rng.shuffle(batches)
            yield from batches


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        last, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            last, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, last + (x != y))
    return row[-1]


class Checks:
    """The lines kept back: real ones by hand, and drawn tills so print is not forgotten."""

    def __init__(self, work, area):
        maker = L.Lines(work, {"till": 1})
        source = L.Source(work / "pack", "val")
        self.sets = {}
        rng = random.Random(11)
        found = {}
        for row in source.rows:
            found.setdefault("phrase" if row[2] == "phrase" else row[3], []).append(row)
        # Strips of real lists, for measuring only (never in the pack for training).
        if (work / "pack" / "lists.json").exists():
            lists = L.Source(work / "pack", "lists")
            items = []
            for row in lists.rows:
                if all(c in maker.index for c in row[5]):
                    image = lists.image(row)
                    items.append((L.pixels(image, image.width), [maker.index[c] for c in row[5]]))
            self.sets["lists"] = L.batched(items, area)
        for name, rows in found.items():
            rng.shuffle(rows)
            items = []
            for row in rows[:500]:
                image = source.image(row)
                items.append((L.pixels(image, L.shape(image.width, image.height)), [maker.index[c] for c in row[5]]))
            self.sets[name] = L.batched(items, area)
        self.sets["till"] = L.batched([maker.ready(rng) for _ in range(500)], area)

    @torch.no_grad()
    def run(self, model, device, heat=1.0):
        """Per kind: exact lines, letters wrong, and doubt: nats a letter costs."""
        model.eval()
        out = {}
        for name, batches in self.sets.items():
            n = exact = wrong = letters = 0
            nats = 0.0
            for x, widths, targets, _ in batches:
                logp = F.log_softmax(model(to_input(x, device)).float() / heat, -1)
                steps = torch.tensor([min(logp.shape[1], math.ceil(w / 8)) for w in widths])
                loss = F.ctc_loss(logp.transpose(0, 1).cpu(), torch.tensor([c for t in targets for c in t]),
                                  steps, torch.tensor([len(t) for t in targets]), reduction="none", zero_infinity=True)
                nats += float(loss.sum())
                best = logp.argmax(-1).cpu().numpy()
                for k, target in enumerate(targets):
                    b = best[k][: steps[k]]
                    read = [int(c) for i, c in enumerate(b) if c and (i == 0 or b[i - 1] != c)]
                    n += 1
                    exact += read == target
                    wrong += distance(read, target)
                    letters += len(target)
            out[name] = {"lines": n, "exact": round(exact / n, 4), "cer": round(wrong / letters, 4),
                         "nats": round(nats / letters, 4)}
        # What the best weights are chosen by: real words cut from photos as the app cuts them
        # count double.
        hands = [out[k] for k in ("phrase", "phrase", "gnhk", "scads", "cross") if k in out] or list(out.values())
        out["hand"] = {k: round(sum(v[k] for v in hands) / len(hands), 4) for k in ("exact", "cer", "nats")}
        return out


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("work", type=Path)
    p.add_argument("name")
    p.add_argument("--hours", type=float, default=1.0, help="how long the whole run may take")
    p.add_argument("--area", type=int, default=10000, help="pixels of width in a batch")
    p.add_argument("--rate", type=float, default=3e-4)
    p.add_argument("--doubt", type=float, default=0.02, help="reward for staying unsure")
    p.add_argument("--anchor", type=float, default=2.0, help="how hard to hold on to how it read print")
    p.add_argument("--workers", type=int, default=2)
    p.add_argument("--every", type=float, default=15, help="minutes between checks")
    p.add_argument("--mix", default="phrase=0.32,real=0.12,words=0.14,hand=0.17,till=0.25")
    p.add_argument("--patience", type=int, default=0, help="stop after this many checks without a gain")
    p.add_argument("--start", type=Path, help="weights to start from instead of the published ones")
    a = p.parse_args()
    out = a.work / "runs" / a.name
    out.mkdir(parents=True, exist_ok=True)
    log = (out / "log.jsonl").open("a")

    def say(**row):
        print(json.dumps(row), flush=True)
        log.write(json.dumps(row) + "\n")
        log.flush()

    device = "cuda" if torch.cuda.is_available() else "cpu"
    torch.manual_seed(1)
    torch.backends.cudnn.benchmark = False
    model = Reader(a.work).to(device)
    if a.start:
        model.load_state_dict(torch.load(a.start, map_location=device, weights_only=True))
    teacher = Reader(a.work).to(device).eval().requires_grad_(False) if a.anchor else None
    slow = Reader(a.work).to(device)
    slow.load_state_dict(model.state_dict())
    decay = [q for q in model.parameters() if q.ndim > 1]
    plain = [q for q in model.parameters() if q.ndim <= 1]
    opt = torch.optim.AdamW([{"params": decay, "weight_decay": 0.02}, {"params": plain, "weight_decay": 0}], lr=a.rate)
    step, spent, seen, best, stale = 0, 0.0, 0, None, 0
    saved = out / "last.pt"
    if saved.exists():
        old = torch.load(saved, map_location=device, weights_only=True)
        model.load_state_dict(old["model"]); slow.load_state_dict(old["slow"]); opt.load_state_dict(old["opt"])
        step, spent, seen, best, stale = (old[k] for k in ("step", "spent", "seen", "best", "stale"))
        say(resumed=step, hours=round(spent / 3600, 2))
    checks = Checks(a.work, a.area)
    if step == 0:
        first = checks.run(slow, device)
        say(step=0, **first)

    def save():
        torch.save({"model": model.state_dict(), "slow": slow.state_dict(), "opt": opt.state_dict(), "step": step,
                    "spent": spent, "seen": seen, "best": best, "stale": stale}, out / "last.part")
        os.replace(out / "last.part", saved)

    stop = []
    signal.signal(signal.SIGTERM, lambda *_: stop.append(1))
    mix = {k: float(v) for k, v in (m.split("=") for m in a.mix.split(","))}
    feed = iter(torch.utils.data.DataLoader(Stream(a.work, mix, a.area, 17 + step), batch_size=None,
                                            num_workers=a.workers, prefetch_factor=6 if a.workers else None,
                                            pin_memory=False))
    total, mark, checked, sums, waited = a.hours * 3600, time.time(), spent, [0.0, 0], 0.0
    training(model)
    while spent < total and not stop:
        t0 = time.time()
        x, widths, targets, printed = next(feed)
        waited += time.time() - t0
        rate = a.rate * min(1, (step + 1) / 500) * (0.02 + 0.98 * 0.5 * (1 + math.cos(math.pi * min(1, spent / total))))
        for g in opt.param_groups:
            g["lr"] = rate
        logits = model(to_input(x, device)).float()
        logp = F.log_softmax(logits, -1)
        steps = torch.tensor([min(logp.shape[1], math.ceil(w / 8)) for w in widths])
        lengths = torch.tensor([len(t) for t in targets])
        ctc = F.ctc_loss(logp.transpose(0, 1), torch.tensor([c for t in targets for c in t]), steps, lengths,
                         reduction="none", zero_infinity=True)
        real = (torch.arange(logp.shape[1])[None] < steps[:, None]).to(device)
        entropy = (-(logp.exp() * logp).sum(-1) * real).sum() / real.sum()
        loss = (ctc / lengths.to(device)).mean() - a.doubt * entropy
        if teacher is not None and any(printed):
            # Print it could already read: go on answering as the published reader does.
            at = torch.tensor(printed, device=device)
            # The whole batch, though only the print counts: a shape the card has not seen
            # yet costs it most of a second.
            with torch.no_grad():
                told = F.log_softmax(teacher(to_input(x, device)).float()[at], -1)
            apart = (told.exp() * (told - logp[at])).sum(-1) * real[at]
            loss = loss + a.anchor * apart.sum() / real[at].sum() * (at.float().mean() * 4)
        opt.zero_grad(set_to_none=True)
        loss.backward()
        norm = torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
        if torch.isfinite(norm):
            opt.step()
        step += 1
        seen += len(widths)
        sums[0] += float(loss.detach()); sums[1] += 1
        keep = min(0.999, step / (step + 200))
        with torch.no_grad():
            for s, m in zip(slow.state_dict().values(), model.state_dict().values()):
                s.lerp_(m, 1 - keep) if s.dtype.is_floating_point else s.copy_(m)
        now = time.time()
        spent += now - mark
        mark = now
        if step % 200 == 0:
            say(step=step, hours=round(spent / 3600, 3), loss=round(sums[0] / sums[1], 4), seen=seen,
                per_second=round(seen / spent, 1), waited=round(waited / max(1, spent), 3), rate=round(rate, 6),
                card_mb=torch.cuda.max_memory_allocated() // 2**20 if device == "cuda" else 0)
            sums = [0.0, 0]
        if spent - checked > a.every * 60 or spent >= total:
            checked = spent
            result = checks.run(slow, device)
            say(step=step, hours=round(spent / 3600, 3), **result)
            if best is None or result["hand"]["nats"] < best:
                best, stale = result["hand"]["nats"], 0
                torch.save(slow.state_dict(), out / "best.pt")
            else:
                stale += 1
            save()
            mark = time.time()
            training(model)
            if a.patience and stale >= a.patience:
                break
            # The desktop comes first.
            while int(next(r for r in open("/proc/meminfo") if r.startswith("MemAvailable")).split()[1]) < 1_500_000:
                time.sleep(60)
                mark = time.time()
    save()
    say(stopped=step, best=best)
    return 0


if __name__ == "__main__":
    sys.exit(main())
