#!/usr/bin/env python3
"""Constrained-random test vectors for the Conv1 accelerator.

Each scenario = 4 windows x 1250 INT8 samples (the input ROM holds exactly four).
Expected feature maps come from the golden integer model (golden/quant_utils.py)
with the REAL weights, biases, M0 and shifts of the trained network.

Constraints: samples in [-127, 127]; scenario classes target noise, sparsity,
rails (saturation), boundary/padding effects and sign-matched patterns.
Usage (from the project root):  python3 scripts/gen_random_vectors.py
"""
import sys
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "golden"))
from quant_utils import int8_conv1d_forward  # noqa: E402


def hv(path, bits, signed=True):
    v = np.array([int(t, 16) for t in Path(path).read_text().split()], dtype=np.int64)
    return np.where(v >= (1 << (bits - 1)), v - (1 << bits), v) if signed else v


w = hv(ROOT / "mem/weights/conv1_weight.hex", 8).reshape(8, 1, 7).astype(np.int8)
b = hv(ROOT / "mem/bias/conv1_bias.hex", 32)
m0 = hv(ROOT / "mem/requant/conv1_m0.hex", 32, signed=False)
sh = hv(ROOT / "mem/requant/conv1_shift.hex", 8)
ecg = hv(ROOT / "mem/input/ecg_test.hex", 8).reshape(4, 1250)
OUT = ROOT / "mem/random"
OUT.mkdir(exist_ok=True)
clip = lambda a: np.clip(a, -127, 127).astype(np.int8)


def matched(c):  # sign-matched to channel c -> drives that channel to its maximum
    return np.array([127 if w[c, 0, k % 7] > 0 else -127 for k in range(1250)], dtype=np.int8)


def impulse(pos, val):
    a = np.zeros(1250, dtype=np.int8); a[pos] = val; return a


def scenarios():
    r = np.random.default_rng(20261206)
    yield "uniform random", [clip(r.integers(-127, 128, 1250)) for _ in range(4)]
    yield "gaussian sigma=20", [clip(r.normal(0, 20, 1250).round()) for _ in range(4)]
    yield "real ECG + noise", [clip(ecg[i] + r.normal(0, 6, 1250).round()) for i in range(4)]
    yield "sparse (80% zero)", [clip(r.integers(-127, 128, 1250) * (r.random(1250) > 0.8)) for _ in range(4)]
    yield "rails: +127, -127, 0, alternating", [np.full(1250, 127, np.int8), np.full(1250, -127, np.int8),
        np.zeros(1250, np.int8), np.array([127 if i % 2 == 0 else -127 for i in range(1250)], np.int8)]
    yield "sign-matched ch0..3", [matched(c) for c in range(4)]
    yield "sign-matched ch4..7", [matched(c) for c in range(4, 8)]
    yield "boundary impulses", [impulse(0, 127), impulse(1249, 127), impulse(2, -127) + impulse(1247, 127), impulse(624, 127)]
    yield "random walk", [clip(np.cumsum(r.integers(-9, 10, 1250))) for _ in range(4)]
    yield "uniform random (2)", [clip(r.integers(-127, 128, 1250)) for _ in range(4)]
    yield "square wave", [clip(np.where((np.arange(1250) // p) % 2 == 0, 100, -100)) for p in (3, 7, 25, 125)]
    yield "ramp / saw", [clip((np.arange(1250) % p) * (254 // p) - 127) for p in (50, 100, 250, 1250)]


summary = []
for n, (name, wins) in enumerate(scenarios()):
    x = np.stack(wins).astype(np.int8)                        # (4,1250)
    y = np.stack([int8_conv1d_forward(x[i:i + 1], w, b, 2, 3, m0, sh, apply_relu=True) for i in range(4)])  # (4,8,625)
    assert y.shape == (4, 8, 625) and y.min() >= 0 and y.max() <= 127
    (OUT / f"scn_{n:02d}_input.hex").write_text("\n".join(f"{int(v) & 0xFF:02x}" for v in x.reshape(-1)) + "\n")
    (OUT / f"scn_{n:02d}_expected.hex").write_text("\n".join(f"{int(v) & 0xFF:02x}" for v in y.reshape(-1)) + "\n")
    summary.append(f"{n:02d}  {name:38s} zeros={int((y==0).sum()):5d}  sat127={int((y==127).sum()):5d}  max={int(y.max())}")
(OUT / "scenarios.txt").write_text("\n".join(summary) + "\n")
print("\n".join(summary))
