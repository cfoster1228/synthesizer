#!/usr/bin/env python3
"""Evens out the loudness of the sounds in core/sounds.gd.

    godot --headless -s tools/render_sounds.gd -- /tmp/snd
    python3 tools/even_out.py /tmp/snd          shows what it finds
    python3 tools/even_out.py /tmp/snd --write  and writes the loudness column

Loudness is measured the way broadcasters do it (ITU-R BS.1770: a filter that
hears about as an ear does, then the loudest 400 milliseconds)."""
import re
import sys
import numpy as np
from scipy.io import wavfile
from scipy.signal import lfilter

RATE = 44100
AIM = {"Bass": -19.0, "Lead": -19.5, "Pluck": -19.0, "Pad": -21.5, "Keys": -19.5, "Voice": -19.5, "Noise": -20.5}

QUIETER = {"Dub Stab": 7.0}             # its echo piles up
LIMIT = {"Diva Stab": 4.0, "Riser": 4.0}  # three styles were mixed with these as they are
CHORDS = {"Dub Stab", "Chord Stab", "House Organ", "Rave Piano", "Tine Piano", "Chapel", "Rave Stab", "Super Saw"}


def k_weight(x):
    """The two filters of BS.1770, worked out for 44.1 kHz."""
    out = x
    for f0, gain, q, kind in ((1681.974450955533, 3.999843853973347, 0.7071752369554196, "shelf"), (38.13547087602444, 0.0, 0.5003270373238773, "high")):
        k = np.tan(np.pi * f0 / RATE)
        if kind == "shelf":
            vh = 10 ** (gain / 20)
            vb = vh ** 0.4996667741545416
            a0 = 1 + k / q + k * k
            b = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0]
        else:
            a0 = 1 + k / q + k * k
            b = [1.0, -2.0, 1.0]
        a = [1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
        out = lfilter(b, a, out)
    return out


def loudest(x, window=0.4):
    n = int(window * RATE)
    p = np.convolve(x * x, np.ones(n) / n, mode="valid") if len(x) >= n else np.array([np.mean(x * x)])
    return 10 * np.log10(max(p.max(), 1e-12)) - 0.691


def main():
    folder, write = sys.argv[1], "--write" in sys.argv
    path = "core/sounds.gd"
    text = open(path).read()
    rows = [m for m in re.finditer(r'^\t\["([^"]+)", "([A-Z][a-z]+)", "([a-z]+)", (.*)\],$', text, re.M)]
    print("sound              group  loudness  peak  half-second  lean   brightness -> volume")
    done = text
    for i, m in enumerate(rows):
        name, group, engine, rest = m.groups()
        _, d = wavfile.read("%s/%02d.wav" % (folder, i))
        x = d.astype(np.float64) / 32768.0
        mono = x.mean(axis=1) / (0.8 * 0.8 * 1.25)      # undo the master volume
        lk = loudest(k_weight(mono))
        peak = np.abs(mono).max()
        spec = np.abs(np.fft.rfft(mono[:RATE] * np.hanning(RATE))) ** 2
        f = np.fft.rfftfreq(RATE, 1 / RATE)
        center = (spec * f).sum() / (spec.sum() + 1e-12)
        # sounds made for chords leave room for the other notes
        aim = AIM[group] - (4.0 if name in CHORDS else 0.0) - QUIETER.get(name, 0.0)
        gain = 10 ** ((aim - lk) / 20)
        # nothing may poke out further than the others, however short it is
        gain = min(gain, 0.62 / max(peak, 1e-6), LIMIT.get(name, 8.0))
        rms5 = 20 * np.log10(np.sqrt(np.mean(mono[: RATE // 2] ** 2)) + 1e-9)
        print("%-18s %-6s %6.1f  %5.2f  %6.1f  %+.3f  %6.0f Hz -> %.2f" % (name, group, lk, peak, rms5, mono[:RATE].mean(), center, gain))
        line = m.group(0)
        new = re.sub(r', (\d), ([0-9.]+), "([^"]*)"\],$', lambda q: ', %s, %.2f, "%s"],' % (q.group(1), gain, q.group(3)), line)
        done = done.replace(line, new)
    if write:
        open(path, "w").write(done)
        print("written")


main()
