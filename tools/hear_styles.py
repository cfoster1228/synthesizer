#!/usr/bin/env python3
"""Listens to what tools/render_styles.gd wrote, as well as a program can:
how loud a style is, how loud its parts are next to each other, and how its
sound is spread from deep to bright.

    python3 tools/hear_styles.py /tmp/sty"""
import glob
import os
import sys
import numpy as np
from scipy.io import wavfile
sys.argv, args = [sys.argv[0], "", ""], sys.argv[1:]
RATE = 44100


def k_weight(x):
    from scipy.signal import lfilter
    k = np.tan(np.pi * 1681.974450955533 / RATE); q = 0.7071752369554196; vh = 10 ** (3.999843853973347 / 20); vb = vh ** 0.4996667741545416
    a0 = 1 + k / q + k * k
    x = lfilter([(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0], [1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0], x)
    k = np.tan(np.pi * 38.13547087602444 / RATE); q = 0.5003270373238773; a0 = 1 + k / q + k * k
    return lfilter([1.0, -2.0, 1.0], [1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0], x)


def lufs(d):
    y = [k_weight(d[:, c]) for c in range(2)]
    n, h = int(0.4 * RATE), int(0.1 * RATE)
    p = np.array([sum(np.mean(c[i:i + n] ** 2) for c in y) for i in range(0, len(d) - n, h)])
    p = p[p > 10 ** (-6.9)]
    if len(p) == 0:
        return -70.0, -70.0
    gate = 10 ** ((10 * np.log10(p.mean()) - 10) / 10)
    return 10 * np.log10(p[p > gate].mean()) - 0.691, 10 * np.log10(np.max(p)) - 0.691


BANDS = [(20, 60), (60, 120), (120, 250), (250, 500), (500, 1000), (1000, 2000), (2000, 4000), (4000, 8000), (8000, 16000)]


def spread(d):
    x = d.mean(axis=1)
    n = 8192
    w = np.hanning(n)
    s = sum(np.abs(np.fft.rfft(x[i:i + n] * w)) ** 2 for i in range(0, len(x) - n, n))
    f = np.fft.rfftfreq(n, 1 / RATE)
    b = np.array([s[(f >= a) & (f < c)].sum() for a, c in BANDS])
    return 10 * np.log10(b / b.sum() + 1e-9)


print("%-15s  loud  max  peak hot%%   drums     a     b     c     d    | %s" % ("", " ".join("%5d" % a for a, _ in BANDS)))
for path in sorted(glob.glob(os.path.join(args[0], "*.wav"))):
    name = os.path.basename(path)[:-4]
    if "-" in name:
        continue
    d = wavfile.read(path)[1].astype(np.float64) / 32768
    whole, top = lufs(d)
    hot = 100 * np.mean(np.abs(d) > 0.8)
    parts = []
    for q in ("drums", "a", "b", "c", "d"):
        f = os.path.join(args[0], "%s-%s.wav" % (name, q))
        v = lufs(wavfile.read(f)[1].astype(np.float64) / 32768)[0]
        parts.append("%5.1f" % v if v > -60 else "    -")
    print("%-15s %5.1f %5.1f %.2f %4.1f   %s    | %s" % (name, whole, top, np.abs(d).max(), hot, " ".join(parts), " ".join("%5.1f" % b for b in spread(d))))
