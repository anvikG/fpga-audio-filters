#!/usr/bin/env python3
"""gen_fir.py: FIR coefficient generator.
31-tap windowed-sinc filters at fs = 8 kHz, quantised to Q1.15.
  mem/fir_lp.mem : low-pass,  cutoff  800 Hz
  mem/fir_hp.mem : high-pass, cutoff 1500 Hz
  mem/fir_bp.mem : band-pass,  500 - 1500 Hz
Also plots the frequency responses to fir_response.png (optional)."""
import numpy as np
from scipy.signal import firwin, freqz
FS, TAPS = 8000, 31
filters = {
    "lp": firwin(TAPS, 800,  fs=FS, window="hamming"),
    "hp": firwin(TAPS, 1500, fs=FS, window="hamming", pass_zero=False),
    "bp": firwin(TAPS, [500, 1500], fs=FS, window="hamming", pass_zero=False),
}
for name, h in filters.items():
    q = np.round(h * 32768).astype(int)
    q = np.clip(q, -32768, 32767)
    with open(f"mem/fir_{name}.mem", "w") as f:
        f.write("\n".join(f"{v & 0xFFFF:04x}" for v in q) + "\n")
    w, H = freqz(q / 32768, worN=[300, 1000, 2500], fs=FS)
    print(f"{name}: gain @300 Hz = {20*np.log10(abs(H[0])):6.1f} dB, "
          f"@1000 Hz = {20*np.log10(abs(H[1])):6.1f} dB, @2500 Hz = {20*np.log10(abs(H[2])):6.1f} dB")
try:
    import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt
    for name, h in filters.items():
        w, H = freqz(h, worN=1024, fs=FS)
        plt.plot(w, 20*np.log10(np.abs(H) + 1e-9), label=name)
    plt.ylim(-80, 5); plt.xlabel("Hz"); plt.ylabel("dB"); plt.grid(); plt.legend()
    plt.savefig("fir_response.png", dpi=120)
except ImportError:
    pass
