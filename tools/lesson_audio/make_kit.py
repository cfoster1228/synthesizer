#!/usr/bin/env python3
"""
Hard SF racer music test kit v0.1: stem generator (a copy, for Sprocket's lessons on sound).
The clips the lessons use are made by render.py next to this file.

Renders every stem of the kit from code, so nothing in it is sampled from anyone's recording.
All stems are exactly 8 bars long and loop without a seam, because every sound is built to be
periodic over the loop (tones sit on whole cycles per loop, and tails wrap round the end).

    python make_kit.py --out build            # WAV masters in build/wav, OGG stems in build/ogg

Then copy build/ogg/*.ogg over the files in ../stems. Needs numpy, scipy and soundfile, plus ffmpeg on
the PATH for the OGG files.

Things worth changing first are near the top: TRANSPOSE (home key), LOOPS (bass and chord loops),
the drum patterns, and MIX (stem levels).
"""
import argparse
import json
import os
import subprocess

import numpy as np
import scipy.fft as sfft
import scipy.signal as sig
import soundfile as sf

# ------------------------------------------------------------------------------ clock
SR = 44100
BAR = 61504                  # samples in one bar: 172.09 BPM. The racer's own kit uses 61568 (171.9 BPM); this
#                              one is a hair faster so that the tempo box in Sprocket reads 172, and so that
#                              eight bars come to a whole number of Sprocket's 128-sample blocks.
NBARS = 8
N = BAR * NBARS              # 492032 samples = 11.157 s
T = N / SR
STEP = BAR / 16.0            # one sixteenth note
NB = N // 2 + 1
FREQS = np.arange(NB) / T    # spectrum bin k is k / T Hz, so every bin is a whole number of cycles per loop
BPM = 240.0 * SR / BAR
SEED = 20261227

# ------------------------------------------------------------------------------ harmony
TRANSPOSE = 0                # semitones. 0 = A natural minor (white keys only)

# bass note for each step of the minor scale (MIDI numbers; 33 = A1 = 55 Hz)
BASS = {1: 33, 3: 36, 4: 38, 5: 28, 6: 29, 7: 31}
# pad voicing for each step: (notes, relative levels). Open voicings with a ninth or a seventh
# added, sharing as many notes as possible from chord to chord.
PAD = {
    1: ([45, 52, 57, 59, 60, 64, 67, 71], [0.30, 0.55, 0.9, 0.8, 1.0, 1.0, 0.7, 0.6]),   # A minor add 9
    4: ([50, 57, 60, 64, 65, 69], [0.5, 0.9, 0.8, 1.0, 1.0, 0.8]),                      # D minor 9
    6: ([53, 57, 60, 64, 67, 72], [0.6, 0.9, 1.0, 1.0, 0.75, 0.55]),                    # F major 9
    3: ([48, 55, 59, 62, 64, 67], [0.45, 0.8, 0.9, 0.7, 1.0, 0.9]),                     # C major 9
    7: ([50, 55, 59, 62, 64, 69], [0.45, 0.8, 0.9, 1.0, 0.9, 0.7]),                     # G six-nine
    5: ([52, 59, 62, 64, 67, 69], [0.55, 0.9, 0.85, 0.9, 1.0, 0.6]),                    # E minor 7 add 11
}
# each loop is a list of (scale step, bars), 8 bars in all. These are the shapes measured in the fifteen tracks.
LOOPS = {
    'a': [(1, 4), (4, 4)],                  # home, then the fourth
    'b': [(6, 4), (1, 4)],                  # the sixth, then home
    'c': [(1, 4), (3, 4)],                  # home, then the third
    'd': [(1, 1), (6, 1), (7, 1), (5, 1)] * 2,   # the busier one: a note a bar
}

# ------------------------------------------------------------------------------ mix (dB, applied after each stem is normalised)
MIX = {'bed': -3.5, 'bass': -3.5, 'drums': -1.5, 'fx': -9.0, 'texture': -27.0}
ROOM = 0.65                  # how much short room sound is mixed into the drums (0 = dry)
PAD_WIDTH = 0.85             # 1 = the pad's two sides are unrelated above 700 Hz, 0 = mono
TARGET_LUFS = -16.0          # loudness of bed_a + bass_a + drums_main + texture_air played together


def midi_hz(m):
    return 440.0 * 2.0 ** ((m + TRANSPOSE - 69) / 12.0)


def db(x):
    return 20 * np.log10(np.maximum(x, 1e-12))


def rms(x):
    return float(np.sqrt(np.mean(np.square(x))))


# ------------------------------------------------------------------------------ loop-periodic helpers
def circ_filter(x, gain):
    """Zero-phase filter that wraps round the loop. gain is a function of frequency in Hz."""
    g = gain(FREQS)
    if x.ndim == 1:
        return sfft.irfft(sfft.rfft(x) * g, N)
    return np.stack([sfft.irfft(sfft.rfft(x[:, c]) * g, N) for c in range(x.shape[1])], axis=1)


def lowpass(fc, order=2):
    return lambda f: 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order))


def highpass(fc, order=2):
    return lambda f: 1.0 / np.sqrt(1.0 + (fc / np.maximum(f, 1e-6)) ** (2 * order))


def bell(f0, gain_db, width_oct=1.0):
    return lambda f: 10.0 ** (gain_db / 20.0 * np.exp(-0.5 * (np.log2(np.maximum(f, 1e-6) / f0) / width_oct) ** 2))


def chain(*gains):
    def g(f):
        out = np.ones_like(f)
        for gn in gains:
            out = out * gn(f)
        return out
    return g


def circ_conv(x, ir):
    """Convolve with an impulse response, wrapping the tail round the loop. x: (N,) or (N, 2); ir: (L, 2)."""
    out = np.zeros((N, 2))
    for c in range(2):
        h = np.zeros(N)
        L = min(len(ir), N)
        h[:L] = ir[:L, c]
        src = x if x.ndim == 1 else x[:, c]
        out[:, c] = sfft.irfft(sfft.rfft(src) * sfft.rfft(h), N)
    return out


def reverb_ir(rng, rt_low, rt_mid, rt_high, length_s, predelay_ms=20.0, onset_ms=10.0, corr=0.0):
    """A room made of decaying noise: three bands with their own decay times, different in each ear."""
    L = int(length_s * SR)
    t = np.arange(L) / SR
    lo = sig.butter(2, 400, 'low', fs=SR, output='sos')
    mid = sig.butter(2, [400, 3000], 'band', fs=SR, output='sos')
    hi = sig.butter(2, 3000, 'high', fs=SR, output='sos')
    chans = []
    common = rng.standard_normal(L)
    for _ in range(2):
        n = np.sqrt(corr) * common + np.sqrt(1.0 - corr) * rng.standard_normal(L)
        ir = (sig.sosfilt(lo, n) * np.exp(-6.91 * t / rt_low) + sig.sosfilt(mid, n) * np.exp(-6.91 * t / rt_mid)
              + sig.sosfilt(hi, n) * np.exp(-6.91 * t / rt_high))
        ir *= 1.0 - np.exp(-t / (onset_ms / 1000.0))
        pd = int(predelay_ms * SR / 1000.0)
        ir = np.concatenate([np.zeros(pd), ir])[:L]
        chans.append(ir / np.sqrt(np.sum(ir ** 2)))
    return np.stack(chans, axis=1)


def seg_env(start, end, attack, release):
    """Swell in from `start`, hold, and let go from `end` (all in samples). The release wraps round the loop."""
    a, r = int(round(attack)), int(round(release))
    L = int(round(end - start)) + r
    e = np.ones(L)
    e[:a] = 0.5 - 0.5 * np.cos(np.pi * np.arange(a) / a)
    e[L - r:] = 0.5 + 0.5 * np.cos(np.pi * np.arange(r) / r)
    out = np.zeros(N)
    np.add.at(out, (int(round(start)) + np.arange(L)) % N, e)
    return out


# ------------------------------------------------------------------------------ bed (pad)
def pad_chord(rng, notes, weights, bw_cents=30.0, n_harm=48, tilt=1.05, fc_dark=1000.0, fc_open=3800.0, octave=0, lo_cut=0.0):
    """
    One sustained chord as a loop-long texture, made the PADsynth way: every harmonic of every note is a
    narrow band of the spectrum with random phase, so the result is a slowly shifting ensemble sound that is
    periodic over the loop. Returns (dark, extra): `extra` is what a more open filter adds on top of `dark`.
    """
    amp_d = np.zeros(NB)
    amp_o = np.zeros(NB)
    for m, w in zip(notes, weights):
        f0 = midi_hz(m + 12 * octave)
        for h in range(1, n_harm + 1):
            f = f0 * h
            if f > 9500:
                break
            sigma = max((2.0 ** (bw_cents / 1200.0) - 1.0) * f * T / 2.0, 0.7)        # width in bins
            c = f * T
            lo = int(max(1, np.floor(c - 4 * sigma)))
            hi = int(min(NB - 1, np.ceil(c + 4 * sigma)))
            k = np.arange(lo, hi + 1)
            prof = np.exp(-0.5 * ((k - c) / sigma) ** 2) / np.sqrt(sigma)
            a = w / h ** tilt
            if lo_cut:
                a *= 1.0 / np.sqrt(1.0 + (lo_cut / f) ** 4)
            amp_d[lo:hi + 1] += a * prof / np.sqrt(1.0 + (f / fc_dark) ** 4)
            amp_o[lo:hi + 1] += a * prof / np.sqrt(1.0 + (f / fc_open) ** 4)
    ph_l = rng.uniform(0, 2 * np.pi, NB)
    spread = np.clip((FREQS - 220.0) / 260.0, 0.0, 1.0) * PAD_WIDTH   # lows stay in the middle, the rest goes wide
    spread = spread * (1.0 - 0.35 * np.clip(np.log2(np.maximum(FREQS, 1.0) / 2500.0) / 1.5, 0.0, 1.0))   # a little narrower again at the top
    ph_r = ph_l + spread * rng.uniform(-np.pi, np.pi, NB)
    dark = np.stack([sfft.irfft(amp_d * np.exp(1j * p), N) for p in (ph_l, ph_r)], axis=1)
    extra = np.stack([sfft.irfft((amp_o - amp_d) * np.exp(1j * p), N) for p in (ph_l, ph_r)], axis=1)
    return dark, extra


def render_bed(rng, loop):
    spans = []
    bar = 0
    for step, nbars in LOOPS[loop]:
        spans.append((step, bar, nbars))
        bar += nbars
    assert bar == NBARS
    quick = max(n for _, _, n in spans) == 1
    attack = (0.30 if quick else 0.95) * SR
    release = (0.85 if quick else 1.9) * SR
    pos = np.arange(N)
    pad = np.zeros((N, 2))
    air = np.zeros((N, 2))
    cache = {}
    for step, b0, nbars in spans:
        if step not in cache:
            notes, weights = PAD[step]
            d, x = pad_chord(rng, notes, weights)
            ad, ax = pad_chord(rng, notes[2:], weights[2:], bw_cents=95.0, n_harm=4, tilt=0.9, fc_dark=3500.0, fc_open=5000.0,
                               octave=2, lo_cut=900.0)
            scale = 1.0 / rms(d)
            cache[step] = (d * scale, x * scale, (ad + ax) / rms(ad + ax))
        d, x, a = cache[step]
        s0, s1 = b0 * BAR, (b0 + nbars) * BAR
        env = seg_env(s0, s1, attack, release)
        if quick:                                      # one slow opening over the whole loop
            u = pos / N
            opening = 0.2 + 0.55 * np.sin(np.pi * u) ** 2
        else:                                          # each chord opens up and closes again
            u = ((pos - s0) % N) / float(s1 - s0 + release)
            opening = 0.12 + 0.7 * np.sin(np.pi * np.clip(u, 0, 1)) ** 1.5
        pad += (env * (1.0))[:, None] * (d + opening[:, None] * x)
        air += (env * (0.4 + 0.6 * opening))[:, None] * a
    dry = pad + 0.20 * air
    ir = reverb_ir(rng, 7.0, 5.5, 2.2, 7.5, predelay_ms=28.0, onset_ms=25.0)
    wet = circ_conv(dry, ir)
    wet *= rms(dry) / rms(wet)
    bed = 0.55 * dry + 0.75 * wet
    bed = circ_filter(bed, chain(highpass(140.0, 2), bell(215.0, -6.5, 0.55), bell(330.0, -2.5, 0.3), bell(1150.0, -4.0, 0.6), lowpass(9000.0, 1)))
    return bed


# ------------------------------------------------------------------------------ bass
def bass_tone(rng, f0):
    """A steady sub note: sine with a few harmonics, plus a quiet pair of detuned saws an octave up for growl."""
    k = int(round(f0 * T))
    spec = np.zeros(NB, complex)
    for h, a in ((1, 1.0), (2, 0.30), (3, 0.14), (4, 0.06)):
        spec[k * h] += a * np.exp(-0.5j * np.pi)
    detune = 8                                          # bins: about 0.7 Hz either side
    for sgn in (-1, 1):
        for h in range(1, 7):
            kk = (2 * k + sgn * detune) * h
            f = kk / T
            spec[kk] += 0.09 / h / np.sqrt(1.0 + (f / 330.0) ** 4) * np.exp(1j * rng.uniform(0, 2 * np.pi))
    return sfft.irfft(spec, N) * N / 2.0


def bass_envelope():
    """Two notes a bar, starting where the kicks fall (steps 1 and 11). Each swells in over 70 ms and is
    fully closed 50 ms before the bar line, which leaves room for the kick and a quiet moment to switch in."""
    env = np.zeros(N)
    A, R, GAP = int(0.070 * SR), int(0.050 * SR), int(0.050 * SR)
    for bar in range(NBARS):
        b0 = bar * BAR
        on2 = b0 + int(round(10 * STEP))
        for s, e in ((b0, on2 - GAP // 2), (on2, b0 + BAR - GAP)):
            L = e - s
            a = np.ones(L)
            a[:A] = 0.5 - 0.5 * np.cos(np.pi * np.arange(A) / A)
            a[L - R:] = 0.5 + 0.5 * np.cos(np.pi * np.arange(R) / R)
            a *= 1.0 - 0.18 * np.arange(L) / L
            env[s:e] = a
    return env


def render_bass(rng, loop):
    x = np.zeros(N)
    env = bass_envelope()
    bar = 0
    tones = {}
    for step, nbars in LOOPS[loop]:
        f0 = midi_hz(BASS[step])
        if step not in tones:
            tones[step] = bass_tone(rng, f0) * (midi_hz(33) / f0) ** 0.6      # even out loudness across notes
        gate = np.zeros(N)
        gate[bar * BAR:(bar + nbars) * BAR] = 1.0
        x += tones[step] * gate * env
        bar += nbars
    x = np.tanh(1.6 * x) / np.tanh(1.6)
    x = circ_filter(x, chain(highpass(28.0, 2), lowpass(320.0, 2)))
    return np.stack([x, x], axis=1)


# ------------------------------------------------------------------------------ drum sounds
def _fade(L, in_s=0.0005, out_s=0.012):
    e = np.ones(L)
    a, r = max(1, int(in_s * SR)), max(1, int(out_s * SR))
    e[:a] = np.arange(a) / a
    e[L - r:] *= np.linspace(1, 0, r)
    return e


_SOS = {}


def _sos(kind, f, order=2):
    key = (kind, tuple(np.atleast_1d(f)), order)
    if key not in _SOS:
        _SOS[key] = sig.butter(order, f, kind, fs=SR, output='sos')
    return _SOS[key]


def _noise2(rng, L, corr=0.55):
    """Stereo noise whose two sides are partly alike: corr 1 is mono, 0 is fully separate."""
    c = rng.standard_normal(L)
    return np.stack([np.sqrt(corr) * c + np.sqrt(1.0 - corr) * rng.standard_normal(L) for _ in range(2)], axis=1)


def _filt2(sos, x):
    return sig.sosfilt(sos, x, axis=0)


def kick(rng, v=1.0):
    L = int(0.34 * SR)
    t = np.arange(L) / SR
    f = 66.0 + 84.0 * np.exp(-t / 0.026) + 60.0 * np.exp(-t / 0.005)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * np.exp(-t / 0.070) + 0.20 * np.sin(2 * ph + 0.4) * np.exp(-t / 0.045)
    n = _noise2(rng, L, 0.8)
    knock = _filt2(_sos('band', [250, 1500]), n) * np.exp(-t / 0.014)[:, None] * 0.65
    click = _filt2(_sos('band', [1800, 7000]), n) * np.exp(-t / 0.0035)[:, None] * 0.45
    x = np.tanh(2.2 * (body[:, None] + knock + click)) / np.tanh(2.2)
    return v * x * _fade(L, out_s=0.03)[:, None]


_SNARE_RING = ((335.0, 0.22, 0.045), (455.0, 0.26, 0.060), (640.0, 0.16, 0.050), (910.0, 0.10, 0.040))


def snare(rng, v=1.0, pitch=1.0, ghost=False):
    L = int((0.16 if ghost else 0.30) * SR)
    t = np.arange(L) / SR
    f1 = 190.0 * pitch * (1.0 + 0.5 * np.exp(-t / 0.010))
    body = 0.55 * np.sin(2 * np.pi * np.cumsum(f1) / SR) * np.exp(-t / (0.030 if ghost else 0.050))
    for f, a, d in _SNARE_RING:                          # shell tones: this is where the middle of the hit comes from
        body += a * np.sin(2 * np.pi * f * pitch * t + rng.uniform(0, 2 * np.pi)) * np.exp(-t / (d * (0.6 if ghost else 1.0)))
    n = _noise2(rng, L, 0.78)
    wires = _filt2(_sos('band', [600, 9500]), n) * (0.75 * np.exp(-t / (0.040 if ghost else 0.085)) + 0.6 * np.exp(-t / 0.010))[:, None]
    low = _filt2(_sos('band', [350, 1800]), n) * np.exp(-t / 0.055)[:, None] * 0.50
    crack = _filt2(_sos('high', 3500), n) * np.exp(-t / 0.002)[:, None] * 0.6
    x = np.tanh(1.7 * (body[:, None] + 0.85 * wires + low + crack)) / np.tanh(1.7)
    return v * x * _fade(L)[:, None]


_HAT_F = (3520.0, 4660.0, 5830.0, 7140.0, 8730.0, 10320.0)
_RIDE_F = (2917.0, 3421.0, 4093.0, 4688.0, 5311.0, 5869.0, 6510.0, 7204.0, 7873.0, 8611.0, 9340.0, 10170.0, 10890.0)


def hat(rng, v=1.0, open_=False):
    L = int((0.30 if open_ else 0.07) * SR)
    t = np.arange(L) / SR
    x = _filt2(_sos('high', 7000, 4), _noise2(rng, L, 0.8))
    for f in _HAT_F:
        p0 = rng.uniform(0, 2 * np.pi)
        for c in range(2):
            x[:, c] += 0.14 * np.sign(np.sin(2 * np.pi * f * t + p0 + rng.uniform(-0.6, 0.6)))
    x = _filt2(_sos('high', 6000), x) * np.exp(-t / (0.11 if open_ else 0.016))[:, None]
    return v * 0.5 * x * _fade(L)[:, None]


_RIDE_WASH = np.random.default_rng(7).uniform(3000.0, 12000.0, 40)


def ride(rng, v=1.0):
    L = int(0.50 * SR)
    t = np.arange(L) / SR
    x = np.zeros((L, 2))
    for f in _RIDE_WASH:
        a, d, p0 = rng.uniform(0.3, 1.0), rng.uniform(0.04, 0.16), rng.uniform(0, 2 * np.pi)
        for c in range(2):
            x[:, c] += a * np.sin(2 * np.pi * f * (1 + rng.uniform(-0.004, 0.004)) * t + p0 + rng.uniform(-0.6, 0.6)) * np.exp(-t / d)
    n = _filt2(_sos('band', [4000, 13000]), _noise2(rng, L, 0.8))
    x = x / 9.0 + n * (0.50 * np.exp(-t / 0.035) + 0.40 * np.exp(-t / 0.20))[:, None]
    return v * x * _fade(L, in_s=0.001)[:, None]


def crash(rng, v=1.0, bright=1.0):
    L = int(1.30 * SR)
    t = np.arange(L) / SR
    x = _filt2(_sos('band', [2500 * bright, 14000]), _noise2(rng, L, 0.5))
    x = x * (0.7 * np.exp(-t / 0.30) + 0.35 * np.exp(-t / 0.75) + 0.8 * np.exp(-t / 0.02))[:, None]
    for f in _RIDE_F[::2]:
        p0 = rng.uniform(0, 2 * np.pi)
        for c in range(2):
            x[:, c] += 0.12 * np.sin(2 * np.pi * f * bright * t + p0 + rng.uniform(-0.8, 0.8)) * np.exp(-t / 0.5)
    return v * 0.6 * x * _fade(L, out_s=0.15)[:, None]


def riser(rng, length):
    """Filtered noise that climbs in pitch and level over `length` samples, stopping 40 ms short of the end."""
    L = int(length)
    t = np.arange(L) / L
    centre = 350.0 * (9000.0 / 350.0) ** (t ** 1.3)
    out = np.zeros((L, 2))
    bands = np.geomspace(300.0, 11000.0, 14)
    for c in range(2):
        n = rng.standard_normal(L)
        for lo, hi in zip(bands[:-1], bands[1:]):
            mid = np.sqrt(lo * hi)
            g = np.exp(-0.5 * (np.log2(centre / mid) / 0.55) ** 2)
            out[:, c] += sig.sosfilt(_sos('band', [lo, hi]), n) * g
    level = (0.02 + 0.98 * t ** 2.2)
    stop = int(0.040 * SR)
    level[L - stop:] = 0.0
    fade = int(0.012 * SR)
    level[L - stop - fade:L - stop] *= np.linspace(1, 0, fade)
    return out * level[:, None]


# ------------------------------------------------------------------------------ drum patterns (steps 1..16 of a bar)
E8 = (1, 3, 5, 7, 9, 11, 13, 15)


def pat(K=(), S=(), G=(), H=(), R=(), O=()):
    return {'K': list(K), 'S': list(S), 'G': list(G), 'H': list(H), 'R': list(R), 'O': list(O)}


LIGHT_A = pat(K=(1, 11), S=(5, 13), H=E8, G=(10,))
LIGHT_B = pat(K=(1, 11), S=(5, 13), H=E8, G=(8, 16))
LIGHT_V = pat(K=(1, 11), S=(5, 13), H=E8, G=(10, 14, 16))
MAIN_A = pat(K=(1, 11), S=(5, 13), G=(4, 8, 10, 16), R=E8, H=(14,))
MAIN_B = pat(K=(1, 3, 11, 12), S=(5, 13), G=(8, 10, 16), R=E8, H=(6,))
MAIN_V1 = pat(K=(1, 11), S=(5, 13), G=(4, 8, 10, 14, 16), R=E8, H=(6,))
MAIN_V2 = pat(K=(1, 3, 11), S=(5, 13), G=(7, 10, 15, 16), R=E8, H=(6, 14))
E16 = (2, 4, 6, 8, 10, 12, 14, 16)
DENSE_A = pat(K=(1, 3, 11, 12), S=(5, 13), G=(4, 8, 10, 16), R=E8, H=E16)
DENSE_B = pat(K=(1, 11, 12), S=(5, 13), G=(2, 8, 10, 15), R=E8, H=E16)
DENSE_V = pat(K=(1, 3, 11, 12), S=(5, 13), G=(4, 8, 10, 15, 15.5, 16), R=E8, H=E16)
STEMS = {
    'drums_light': [LIGHT_A, LIGHT_B, LIGHT_A, LIGHT_B, LIGHT_A, LIGHT_B, LIGHT_A, LIGHT_V],
    'drums_main': [MAIN_A, MAIN_B, MAIN_A, MAIN_V1, MAIN_A, MAIN_B, MAIN_A, MAIN_V2],
    'drums_dense': [DENSE_A, DENSE_B, DENSE_A, DENSE_B, DENSE_A, DENSE_B, DENSE_A, DENSE_V],
}
# one-bar fills: the first half keeps the beat, the second half is a list of (step, sound, level, pitch)
FILLS = [
    [(9, 'K', 1.0, 1), (9, 'S', .30, 1), (10, 'S', .38, 1), (11, 'S', .46, 1), (12, 'S', .55, 1), (13, 'S', .66, 1), (14, 'S', .78, 1), (15, 'S', .90, 1), (16, 'S', 1.0, 1)],
    [(9, 'K', 1.0, 1), (10, 'K', .8, 1), (11, 'S', .6, 1.0), (12, 'S', .68, 1.08), (13, 'S', .76, 1.17), (14, 'S', .84, 1.27), (15, 'S', .92, 1.38), (16, 'S', 1.0, 1.5)],
    [(9, 'S', .9, 1), (9.5, 'S', .5, 1), (10, 'S', .7, 1), (13, 'S', .6, 1), (14, 'S', .72, 1), (15, 'S', .86, 1), (16, 'S', 1.0, 1)],
    [(9, 'K', 1.0, 1), (10, 'S', .8, 1), (11, 'K', .9, 1), (12, 'S', .8, 1), (13, 'S', .7, 1), (14, 'S', .8, 1), (15, 'S', .9, 1), (16, 'S', 1.0, 1)],
    [(9, 'S', .9, .90), (11, 'S', .85, .80), (12, 'S', .8, .72), (13, 'S', .9, .65), (15, 'S', .9, .58), (16, 'S', 1.0, .52)],
    [(13, 'S', .45, 1), (13.5, 'S', .5, 1), (14, 'S', .58, 1), (14.5, 'S', .66, 1), (15, 'S', .76, 1), (15.5, 'S', .86, 1), (16, 'S', 1.0, 1)],
    [(9, 'K', 1.0, 1), (10, 'S', .8, 1), (12, 'S', .85, 1), (13, 'K', .9, 1), (14, 'S', .8, 1), (15, 'S', .9, 1), (16, 'S', 1.0, 1)],
    [(9, 'S', 1.0, 1), (10, 'S', .35, 1), (11, 'S', 1.0, 1.1), (12, 'S', .4, 1), (13, 'S', 1.0, 1.2), (14, 'S', .5, 1), (15, 'S', .7, 1.2), (16, 'S', 1.0, 1.3)],
]


def place(buf, shot, pos, gain=1.0, pan=0.0):
    idx = (int(round(pos)) + np.arange(len(shot))) % N
    gl = gain * np.cos((pan + 1) * np.pi / 4) * np.sqrt(2)
    gr = gain * np.sin((pan + 1) * np.pi / 4) * np.sqrt(2)
    if shot.ndim == 1:
        buf[idx, 0] += shot * gl
        buf[idx, 1] += shot * gr
    else:
        buf[idx, 0] += shot[:, 0] * gl
        buf[idx, 1] += shot[:, 1] * gr


def step_pos(rng, bar, step, late_ms=0.0, jitter_ms=0.0):
    swing = 0.09 * STEP if float(step).is_integer() and int(step) % 2 == 0 else 0.0      # light shuffle on the off sixteenths
    return bar * BAR + (step - 1) * STEP + swing + (late_ms + rng.normal(0, jitter_ms)) * SR / 1000.0


def lay_pattern(rng, buf, bar, p, max_step=16.99, ghost_gain=1.0):
    vary = lambda: 10 ** (rng.uniform(-1.2, 1.2) / 20)
    for s in p['K']:
        if s <= max_step:
            place(buf, kick(rng, vary() * (1.0 if s in (1, 11) else 0.8)), step_pos(rng, bar, s, 0, 0.5))
    for s in p['S']:
        if s <= max_step:
            place(buf, snare(rng, 0.92 * vary(), 1.0 + rng.uniform(-0.01, 0.01)), step_pos(rng, bar, s, 2.0, 1.5))
    for s in p['G']:
        if s <= max_step:
            place(buf, snare(rng, ghost_gain * rng.uniform(0.42, 0.58), 0.97 + rng.uniform(-0.02, 0.02), ghost=True), step_pos(rng, bar, s, 6.0, 3.0))
    for s in p['R']:
        if s <= max_step:
            place(buf, ride(rng, (0.44 if (s - 1) % 4 == 0 else 0.34) * vary()), step_pos(rng, bar, s, 0, 2.5), pan=0.30)
    for s in p['H']:
        if s <= max_step:
            place(buf, hat(rng, ghost_gain * (0.85 if (s - 1) % 4 == 0 else 0.62) * vary()), step_pos(rng, bar, s, 0, 2.5), pan=-0.25)
    for s in p['O']:
        if s <= max_step:
            place(buf, hat(rng, 0.45 * vary(), open_=True), step_pos(rng, bar, s, 0, 2.5), pan=-0.25)


def compress(x, thresh_db=-22.0, ratio=3.0, attack_ms=3.0, release_ms=120.0):
    """A plain compressor that squeezes the hits so the tails come up, run twice round the loop to settle."""
    dec = 8
    det = np.abs(x).max(axis=1)
    L = (N // dec) * dec
    det = det[:L].reshape(-1, dec).max(axis=1)
    det = np.concatenate([det, det])
    a = np.exp(-1.0 / (attack_ms * 0.001 * SR / dec))
    r = np.exp(-1.0 / (release_ms * 0.001 * SR / dec))
    env = np.zeros(len(det))
    e = 0.0
    for i, d in enumerate(det):
        e = a * e + (1 - a) * d if d > e else r * e + (1 - r) * d
        env[i] = e
    env = env[len(det) // 2:]
    over = np.maximum(db(env) - thresh_db, 0.0)
    gain_db = -over * (1.0 - 1.0 / ratio)
    g = np.interp(np.arange(N), np.arange(len(gain_db)) * dec + dec / 2, gain_db, period=N)
    return x * (10 ** (g / 20.0))[:, None]


DRUM_REF = 1.25              # a typical dry peak; every drum stem is scaled by this same number
DRUM_CEILING = 0.72


def drum_bus(rng_room, dry, squeeze=True, fixed_gain=True):
    x = dry / (DRUM_REF if fixed_gain else np.abs(dry).max())
    x = np.tanh(1.15 * x) / np.tanh(1.15)
    if squeeze:
        x = compress(x)
    room = circ_conv(x, reverb_ir(rng_room, 0.65, 0.58, 0.36, 1.0, predelay_ms=4.0, onset_ms=2.0, corr=0.55))
    room = circ_filter(room, chain(highpass(180.0, 2), bell(800.0, 2.0, 1.2)))      # the room stays out of the low end
    x = x + ROOM * room * rms(x) / rms(room)
    x = circ_filter(x, chain(highpass(38.0, 2), bell(520.0, 2.5, 1.0), bell(3300.0, 2.0, 0.9), lowpass(16000.0, 2)))
    return DRUM_CEILING * np.tanh(x / DRUM_CEILING) if squeeze else x


def render_drums(rng, name):
    buf = np.zeros((N, 2))
    for bar, p in enumerate(STEMS[name]):
        lay_pattern(rng, buf, bar, p, ghost_gain=1.3 if name == 'drums_dense' else 1.0)
    return buf


def render_fills(rng):
    buf = np.zeros((N, 2))
    for bar, fill in enumerate(FILLS):
        lay_pattern(rng, buf, bar, MAIN_A, max_step=8.0)
        for s, kind, v, pitch in fill:
            if kind == 'K':
                place(buf, kick(rng, v), step_pos(rng, bar, s, 0, 0.5))
            else:
                place(buf, snare(rng, 0.92 * v, pitch, ghost=v < 0.5), step_pos(rng, bar, s, 2.0, 1.5))
    return buf


def render_dropouts(rng):
    """The main beat with the end of each bar missing: odd bars lose their last two beats, even bars their last one."""
    buf = np.zeros((N, 2))
    for bar in range(NBARS):
        lay_pattern(rng, buf, bar, MAIN_A if bar % 2 == 0 else MAIN_B, max_step=8.0 if bar % 2 == 0 else 12.0)
    return buf


def render_impacts(rng):
    buf = np.zeros((N, 2))
    for bar in range(NBARS):
        place(buf, crash(rng, 1.0, 1.0 if bar % 2 == 0 else 1.25), bar * BAR)
    return buf


def render_risers(rng):
    buf = np.zeros((N, 2))
    for bar in range(NBARS):
        buf[bar * BAR:(bar + 1) * BAR] += riser(rng, BAR)
    return buf


def render_texture(rng):
    """Quiet air: band-limited noise that is the same length as the loop, with a slow swell."""
    amp = np.zeros(NB)
    band = (FREQS > 180) & (FREQS < 7000)
    amp[band] = 1.0 / np.sqrt(FREQS[band])
    amp *= 1.0 / np.sqrt(1.0 + (FREQS / 5000.0) ** 4)
    x = np.stack([sfft.irfft(amp * np.exp(1j * rng.uniform(0, 2 * np.pi, NB)), N) for _ in range(2)], axis=1)
    t = np.arange(N) / N
    swell = 1.0 + 0.25 * np.sin(2 * np.pi * t) + 0.15 * np.sin(2 * np.pi * 3 * t + 1.3)
    return x * swell[:, None]


# ------------------------------------------------------------------------------ build
def render_all():
    stems = {}
    for loop in LOOPS:
        stems['bed_' + loop] = ('bed', render_bed(np.random.default_rng(SEED + 10 + ord(loop)), loop))
        stems['bass_' + loop] = ('bass', render_bass(np.random.default_rng(SEED + 20), loop))
    for i, name in enumerate(STEMS):
        stems[name] = ('drums', drum_bus(np.random.default_rng(SEED + 99), render_drums(np.random.default_rng(SEED + 30 + i), name)))
    stems['drums_fills'] = ('drums', drum_bus(np.random.default_rng(SEED + 99), render_fills(np.random.default_rng(SEED + 40))))
    stems['drums_dropouts'] = ('drums', drum_bus(np.random.default_rng(SEED + 99), render_dropouts(np.random.default_rng(SEED + 41))))
    stems['fx_impact'] = ('fx', drum_bus(np.random.default_rng(SEED + 99), render_impacts(np.random.default_rng(SEED + 42)), squeeze=False, fixed_gain=False))
    stems['fx_riser'] = ('fx', circ_filter(render_risers(np.random.default_rng(SEED + 43)), highpass(250.0, 2)))
    stems['texture_air'] = ('texture', render_texture(np.random.default_rng(SEED + 44)))
    return stems


def level_stems(stems):
    """Set each family's level from one reference stem, then scale the whole kit to the loudness target."""
    import pyloudnorm as pyln
    ref = {'bed': 'bed_a', 'bass': 'bass_a', 'drums': 'drums_main', 'fx': 'fx_impact', 'texture': 'texture_air'}
    out = {}
    for name, (family, x) in stems.items():
        r = stems[ref[family]][1]
        norm = 1.0 / (np.abs(r).max() if family in ('drums', 'fx') else rms(r) * 4.0)
        out[name] = x * norm * 10 ** (MIX[family] / 20.0)
    mix = out['bed_a'] + out['bass_a'] + out['drums_main'] + out['texture_air']
    lufs = pyln.Meter(SR).integrated_loudness(np.concatenate([mix, mix]))
    scale = 10 ** ((TARGET_LUFS - lufs) / 20.0)
    return {k: v * scale for k, v in out.items()}, scale


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', default='build')
    ap.add_argument('--no-ogg', action='store_true')
    ap.add_argument('--quality', default='7', help='Vorbis quality for the OGG stems')
    a = ap.parse_args()
    wav_dir, ogg_dir = os.path.join(a.out, 'wav'), os.path.join(a.out, 'ogg')
    os.makedirs(wav_dir, exist_ok=True)
    os.makedirs(ogg_dir, exist_ok=True)
    stems, scale = level_stems(render_all())
    # Eight bars of nothing. The engine needs a real clip to switch to when a layer is off (see music_director.gd).
    stems['silence'] = np.zeros((N, 2))
    info = {'sample_rate': SR, 'bar_samples': BAR, 'bars': NBARS, 'loop_samples': N, 'bpm': BPM, 'transpose': TRANSPOSE, 'stems': {}}
    for name, x in sorted(stems.items()):
        mono = name.startswith('bass_') or name == 'silence'
        data = x[:, 0] if mono else x
        peak = float(np.abs(data).max())
        assert peak < 0.99, (name, peak)
        path = os.path.join(wav_dir, name + '.wav')
        sf.write(path, data, SR, subtype='PCM_24')
        info['stems'][name] = {'peak_dbfs': round(float(db(max(peak, 1e-9))), 2), 'rms_dbfs': round(float(db(max(rms(data), 1e-9))), 2), 'channels': 1 if mono else 2}
        if not a.no_ogg:
            # Small Ogg pages (20 ms instead of ffmpeg's 1 s): when Godot jumps into a stem at a bar line it has to
            # decode from the start of the page before, on the audio thread. Measured: 2.7 ms per jump with 1 s pages,
            # 0.07 ms with 20 ms pages, for 4% more bytes.
            subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', path, '-fflags', '+bitexact', '-c:a', 'libvorbis', '-q:a', a.quality,
                            '-page_duration', '20000',
                            os.path.join(ogg_dir, name + '.ogg')], check=True)
        print(f"{name:<16} peak {db(max(peak, 1e-9)):6.1f} dBFS   rms {db(max(rms(data), 1e-9)):6.1f} dBFS")
    json.dump(info, open(os.path.join(a.out, 'kit.json'), 'w'), indent=1)
    print(f"tempo {BPM:.4f} BPM, loop {N} samples ({T:.3f} s), written to {a.out}")


if __name__ == '__main__':
    main()
