#!/usr/bin/env python3
"""Teaches the published PP-OCRv6 small reader (Apache 2.0) handwriting.

    python train.py WORK NAME [--hours 1.5] [--area 14000] [--rate 3e-4] ...

Run it again with the same NAME and it goes on where it stopped. See README.md.
"""

import argparse
import contextlib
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


def half(device):
    """Half precision where the card has bfloat16 (RTX 30xx and later). It keeps the range of
    a float, so no loss scaling; the loss itself is always worked out in full."""
    able = device == "cuda" and torch.cuda.is_bf16_supported(including_emulation=False)
    return torch.autocast("cuda", dtype=torch.bfloat16, enabled=able) if device == "cuda" else contextlib.nullcontext()


class Stream(torch.utils.data.IterableDataset):
    def __init__(self, maker, area, seed):
        self.args = (maker, area, seed)

    def __iter__(self):
        maker, area, seed = self.args
        info = torch.utils.data.get_worker_info()
        rng = random.Random(seed * 1000 + (info.id if info else 0))
        # Some batches' worth at a time: enough of one width together, soon enough.
        some = max(224, area // 100)
        # A tensor travels through /dev/shm, which is tiny in many containers; an array does not.
        room = os.statvfs("/dev/shm")
        roomy = room.f_bavail * room.f_frsize > 2e9
        while True:
            batches = L.batched([maker.ready(rng) for _ in range(some)], area)
            rng.shuffle(batches)
            for x, *rest in batches:
                yield torch.from_numpy(x) if roomy else x, *rest
            # hands.py may have finished another part.
            maker.look()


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
        self.sets, rng = {}, random.Random(11)
        kept = L.Source(work / "pack", "val")
        # Pictures as they are, a few of every writer.
        for source, kind in kept.groups:
            if source == "hands":
                continue
            maker = L.Lines(work, {"till": 1})
            rows = [(part, int(i)) for part, own in kept.groups[source, kind] for i in own]
            rng.shuffle(rows)
            items = []
            for row in rows[:500]:
                image = kept.image(row)
                items.append((L.pixels(image, L.shape(image.width, image.height)), [maker.index[c] for c in kept.text(row)]))
            self.sets["phrase" if kind == "phrase" else source] = L.batched(items, area)
        # Words set side by side of writers never seen, and drawn tills so print is not forgotten.
        for name, kind, split in (("joined", "joined", "val"), ("till", "till", "train")):
            maker = L.Lines(work, {kind: 1}, split)
            if maker.now:
                self.sets[name] = L.batched([maker.ready(rng) for _ in range(500)], area)

    @torch.no_grad()
    def run(self, model, device, heat=1.0):
        """Per kind: exact lines, letters wrong, and doubt: nats a letter costs."""
        model.eval()
        out = {}
        for name, batches in self.sets.items():
            n = exact = wrong = letters = 0
            nats = 0.0
            for x, widths, targets, _ in batches:
                with half(device):
                    seen = model(to_input(x, device))
                logp = F.log_softmax(seen.float() / heat, -1)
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
        hands = [out[k] for k in ("phrase", "phrase", "joined", "joined", "gnhk", "scads", "cross") if k in out] or list(out.values())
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
    p.add_argument("--warm", type=int, default=500, help="steps until the full rate")
    p.add_argument("--workers", type=int, default=2)
    p.add_argument("--every", type=float, default=15, help="minutes between checks, each keeps its weights")
    p.add_argument("--save", type=float, default=10, help="minutes between saves to go on from")
    p.add_argument("--until", type=float, default=0, help="stop by this time, in seconds since 1970")
    p.add_argument("--seed", type=int, default=17)
    p.add_argument("--mix", default="joined=0.34,phrase=0.10,real=0.14,words=0.06,hand=0.06,amount=0.04,till=0.26")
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
    opt = torch.optim.AdamW([{"params": decay, "weight_decay": 0.02}, {"params": plain, "weight_decay": 0}], lr=a.rate,
                            fused=device == "cuda")
    moving = [(s, m) for s, m in zip(slow.state_dict().values(), model.state_dict().values()) if s.dtype.is_floating_point]
    moving = [list(side) for side in zip(*moving)]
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
    # The workers are copies of this process: they share what is read here.
    maker = L.Lines(a.work, mix)
    if not maker.now:
        raise SystemExit("nothing to train on in WORK/pack")
    feed = iter(torch.utils.data.DataLoader(Stream(maker, a.area, a.seed + step), batch_size=None, num_workers=a.workers,
                                            collate_fn=lambda batch: batch,
                                            prefetch_factor=6 if a.workers else None, pin_memory=device == "cuda",
                                            multiprocessing_context="fork" if a.workers else None))
    total, mark, checked, kept, sums, waited, bad = a.hours * 3600, time.time(), spent, spent, [0.0, 0], 0.0, 0
    if a.until:
        total = min(total, spent + a.until - mark)
    small = int(open("/proc/meminfo").readline().split()[1]) < 24_000_000
    training(model)
    while spent < total and not stop:
        t0 = time.time()
        x, widths, targets, printed = next(feed)
        waited += time.time() - t0
        rate = a.rate * min(1, (step + 1) / a.warm) * (0.02 + 0.98 * 0.5 * (1 + math.cos(math.pi * min(1, spent / total))))
        for g in opt.param_groups:
            g["lr"] = rate
        x = to_input(x, device)
        with half(device):
            logits = model(x)
        logp = F.log_softmax(logits.float(), -1)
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
            with torch.no_grad(), half(device):
                told = teacher(x)
            told = F.log_softmax(told.float()[at], -1)
            apart = (told.exp() * (told - logp[at])).sum(-1) * real[at]
            loss = loss + a.anchor * apart.sum() / real[at].sum() * (at.float().mean() * 4)
        opt.zero_grad(set_to_none=True)
        loss.backward()
        norm = torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
        if torch.isfinite(norm):
            opt.step()
            bad = 0
        else:
            bad += 1
            if bad > 50:
                raise SystemExit("the loss is no number any more: a lower --rate")
        step += 1
        seen += len(widths)
        sums[0] += float(loss.detach()); sums[1] += 1
        keep = min(0.999, step / (step + 200))
        with torch.no_grad():
            torch._foreach_lerp_(moving[0], moving[1], 1 - keep)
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
            torch.save(slow.state_dict(), out / f"at-{round(spent / 60):03d}.pt")
            if best is None or result["hand"]["nats"] < best:
                best, stale = result["hand"]["nats"], 0
                torch.save(slow.state_dict(), out / "best.pt")
            else:
                stale += 1
            save()
            kept = spent
            mark = time.time()
            training(model)
            if a.patience and stale >= a.patience:
                break
            # The desktop comes first.
            while small and int(next(r for r in open("/proc/meminfo") if r.startswith("MemAvailable")).split()[1]) < 1_500_000:
                time.sleep(60)
                mark = time.time()
        elif spent - kept > a.save * 60:
            save()
            kept, mark = spent, time.time()
    save()
    say(stopped=step, best=best)
    return 0


if __name__ == "__main__":
    sys.exit(main())
