#!/usr/bin/env python3
"""Compare the simulated FIR outputs with an integer NumPy model.

Reads tb/fir_out.txt (input, low-pass, high-pass per line, from tb_fir.v),
checks every sample is bit-exact, then reports how much of each demo tone
(300 Hz and 2.5 kHz) gets through each filter.
"""
import sys
import numpy as np

FS = 8000


def coeffs(name):
    v = np.array([int(s, 16) for s in open(f"mem/fir_{name}.mem").read().split()])
    return np.where(v > 32767, v - 65536, v)


def model(x, h):
    acc = np.convolve(x, h)[: len(x)]
    return np.clip(acc >> 15, -32768, 32767)


def tone(x, f):
    x = x[80:]  # skip the filter's start-up transient (800 -> 720 samples)
    n = np.arange(len(x))
    return abs((x * np.exp(-2j * np.pi * f * n / FS)).mean())


d = np.loadtxt("tb/fir_out.txt", dtype=np.int64)
x, ok = d[:, 0], True
for col, name in ((1, "lp"), (2, "hp")):
    bad = int((model(x, coeffs(name)) != d[:, col]).sum())
    ok &= bad == 0
    g = [20 * np.log10(tone(d[:, col], f) / tone(x, f)) for f in (300, 2500)]
    print(f"{name}: {bad} mismatches in {len(x)} samples, 300 Hz {g[0]:.1f} dB, 2.5 kHz {g[1]:.1f} dB")
print("PASS" if ok else "FAIL")
sys.exit(not ok)
