#!/usr/bin/env python3
"""
Renders the clips that the "Know the genres" lessons stack into whole tracks: eight bars each of the
drums, basses, pads and tunes that a style is usually made of. Everything is synthesized. No recording,
no sampled break and nobody's melody is in here; the tunes were written for these lessons.

    python tools/lesson_audio/genres.py          # writes lessons/audio/*.ogg
    python tools/lesson_audio/genres.py jungle   # only the clips whose names start with "jungle"

Each style has its own bar length. All of them are whole numbers of Sprocket's 128-sample blocks, so any
number of bars loops exactly. Needs numpy, scipy, soundfile, pyloudnorm and ffmpeg.
"""
import os
import subprocess
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_kit as k
from render import lufs, mono

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', '..', 'lessons', 'audio')
SR = k.SR
# samples in a bar, and how far the key is from A minor (in semitones)
CLOCKS = {
    'atmos': (61504, 0),        # 172 BPM, the racer's kit
    'jungle': (64128, -4),      # 165, F minor
    'atmo': (62208, 2),         # 170, B minor
    'core': (52864, -2),        # 200, G minor
    'dub': (75520, -4),         # 140, F minor
    'wave': (75520, 1),         # 140, B flat minor
    'phonk': (75520, -2),       # 140, G minor
}


def rng(i):
    return np.random.default_rng(k.SEED + 1000 + i)


def clock(name):
    """Point the kit's functions at another tempo and key."""
    k.BAR, k.TRANSPOSE = CLOCKS[name]
    k.N = k.BAR * k.NBARS
    k.T = k.N / SR
    k.STEP = k.BAR / 16.0
    k.NB = k.N // 2 + 1
    k.FREQS = np.arange(k.NB) / k.T


hz = lambda m: k.midi_hz(m)
flt = lambda x, *g: k.circ_filter(x, k.chain(*g))
at = lambda bar, step: bar * k.BAR + (step - 1) * k.STEP        # bars count from 0, steps from 1
steps = lambda n: int(n * k.STEP)


def put(buf, x, pos, gain=1.0):
    """Add a mono sound at a place in the loop; what hangs over the end comes in at the start."""
    np.add.at(buf, (int(round(pos)) + np.arange(len(x))) % k.N, gain * x)


# ---------------------------------------------------------------------- making tones
def shape(L, attack, release, decay=None):
    e = np.ones(L)
    a, r = max(1, min(int(attack * SR), L // 2)), max(1, min(int(release * SR), L // 2))
    e[:a] = 0.5 - 0.5 * np.cos(np.pi * np.arange(a) / a)
    e[L - r:] *= 0.5 + 0.5 * np.cos(np.pi * np.arange(r) / r)
    if decay:
        e *= np.exp(-np.arange(L) / SR / decay)
    return e


def saw(f, L, phase=0.0):
    """A sawtooth without the harsh digital edge (polyBLEP). f may change over time."""
    dt = np.broadcast_to(np.asarray(f, float) / SR, (L,))
    ph = (phase + np.cumsum(dt)) % 1.0
    y = 2.0 * ph - 1.0
    lo, hi = ph < dt, ph > 1.0 - dt
    t = ph[lo] / dt[lo]
    y[lo] -= 2 * t - t * t - 1.0
    t = (ph[hi] - 1.0) / dt[hi]
    y[hi] -= t * t + 2 * t + 1.0
    return y


def square(f, L, phase=0.0):
    return 0.5 * (saw(f, L, phase) - saw(f, L, phase + 0.5))


def swept_lowpass(x, fc):
    """A resonant low-pass whose cutoff follows the array fc (Hz): a state-variable filter, sample by sample."""
    out = np.empty(len(x))
    lo = ba = 0.0
    g = 2.0 * np.sin(np.pi * np.clip(fc, 20, 9000) / SR / 2)      # run twice per sample, so it stays stable
    q = 0.75
    for i in range(len(x)):
        for _ in range(2):
            lo += g[i] * ba
            ba += g[i] * (x[i] - lo - q * ba)
        out[i] = lo
    return out


def glide(f0, f1, L, start, seconds):
    """f0 until `start` (0..1 of the note), then a slide to f1."""
    t = (np.arange(L) - start * L) / (seconds * SR)
    return f0 * (f1 / f0) ** np.clip(t, 0, 1)


def sub_note(f, L, drive=1.3, harmonics=(1.0, 0.20, 0.07), attack=0.008, release=0.05, decay=None):
    ph = 2 * np.pi * np.cumsum(np.broadcast_to(f, (L,))) / SR
    x = sum(a * np.sin((i + 1) * ph) for i, a in enumerate(harmonics))
    return np.tanh(drive * x) / np.tanh(drive) * shape(L, attack, release, decay)


def echo(x, delay_steps, feedback, repeats, dark=2600.0, wet=0.6):
    """Repeats that get quieter and duller, the dub way. They run round the loop."""
    out, tail = x.copy(), x
    for _ in range(repeats):
        tail = flt(np.roll(tail, int(round(delay_steps * k.STEP))), k.lowpass(dark, 1), k.highpass(180, 1)) * feedback
        out = out + wet / feedback * tail
    return out


def room(x, seed, seconds, mix, pre=20.0, low_cut=220.0):
    ir = k.reverb_ir(rng(seed), seconds, seconds * 0.9, seconds * 0.5, seconds * 1.3, predelay_ms=pre, onset_ms=12.0)
    wet = mono(flt(k.circ_conv(x, ir), k.highpass(low_cut, 2)))
    return x + mix * wet * k.rms(x) / max(k.rms(wet), 1e-9)


def pads(loop, chords=None, seed=0):
    """The kit's pad playing another loop of chords: [(chord, bars), ...]."""
    keep_pad, keep_loops = dict(k.PAD), dict(k.LOOPS)
    k.PAD.update(chords or {})
    k.LOOPS['x'] = loop
    try:
        return mono(k.render_bed(rng(seed), 'x'))
    finally:
        k.PAD.clear(); k.PAD.update(keep_pad)
        k.LOOPS.clear(); k.LOOPS.update(keep_loops)


# ---------------------------------------------------------------------- drum sounds the kit does not have
def clap(r, v=1.0):
    L = int(0.26 * SR)
    t = np.arange(L) / SR
    env = 0.55 * np.exp(-t / 0.075)
    for d in (0.0, 0.010, 0.021):
        env += (t >= d) * np.exp(-np.maximum(t - d, 0) / 0.004)
    x = k._filt2(k._sos('band', [850, 5200]), k._noise2(r, L, 0.8)) * env[:, None]
    return v * 0.9 * x * k._fade(L)[:, None]


def hard_kick(r, v=1.0, length=0.30):
    """The stadium kind: a long fall in pitch, driven until it is nearly square."""
    L = int(length * SR)
    t = np.arange(L) / SR
    f = 47.0 + 210.0 * np.exp(-t / 0.022) + 420.0 * np.exp(-t / 0.004)
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.16)
    x = np.tanh(3.6 * x) * k._fade(L, out_s=0.04)
    return v * np.stack([x, x], axis=1)


def backwards(shot):
    return shot[::-1] * np.linspace(0, 1, len(shot))[:, None] ** 1.5


def beat(seed, bars, crash_on=(), late=1.0, extra=None):
    """Bars of the kit's step patterns, with a crash on the first beat of the bars in crash_on."""
    r = rng(seed)
    buf = np.zeros((k.N, 2))
    for b, p in enumerate(bars):
        k.lay_pattern(r, buf, b, p, ghost_gain=late)
    for b in crash_on:
        k.place(buf, k.crash(r, 0.55), b * k.BAR)
    if extra:
        extra(r, buf)
    return buf


def sampled(x, top=11000.0, bits=9):
    """As if the break had been through an old sampler: no air on top, a little grit underneath."""
    x = np.tanh(1.5 * x / np.abs(x).max())
    x = np.round(x * 2 ** (bits - 1)) / 2 ** (bits - 1)
    return flt(x, k.lowpass(top, 3))


bus = lambda buf, seed=99: mono(k.drum_bus(rng(seed), buf))
E8, E16 = k.E8, k.E16
pat = k.pat


# ---------------------------------------------------------------------- 172: more for the racer's own kit
def bell(f, L):
    t = np.arange(L) / SR
    x = np.zeros(L)
    for m, a, d in ((1, 1.0, 0.55), (2.0, 0.42, 0.34), (3.01, 0.20, 0.20), (5.42, 0.10, 0.09)):
        x += a * np.sin(2 * np.pi * f * m * t) * np.exp(-t / d)
    return x * shape(L, 0.002, 0.05)


def tune_bells():
    """A music-box line over loop b (F, then A minor): few notes, long echoes."""
    clock('atmos')
    buf = np.zeros(k.N)
    line = {0: [(1, 72), (4, 76), (7, 79), (11, 76)], 1: [(1, 77), (7, 76)], 2: [(1, 72), (4, 76), (7, 79), (11, 84)], 3: [(3, 83), (9, 79)],
            4: [(1, 71), (4, 76), (7, 79), (11, 76)], 5: [(1, 72), (7, 71)], 6: [(1, 69), (4, 72), (7, 76), (11, 79)], 7: [(3, 76), (9, 71)]}
    r = rng(1)
    for b, notes in line.items():
        for s, m in notes:
            put(buf, bell(hz(m), int(1.6 * SR)), at(b, s), r.uniform(0.75, 1.0))
    return room(echo(buf, 3, 0.55, 5, 3200, 0.55), 2, 3.2, 0.9)


VOWELS = {'ah': ((850, 1.0, 130), (1220, 0.6, 150), (2810, 0.22, 220)), 'oo': ((340, 1.0, 90), (750, 0.35, 110), (2550, 0.06, 200)),
          'eh': ((610, 1.0, 110), (1950, 0.45, 170), (2700, 0.25, 220))}


def voice(f0, L, v0='oo', v1='ah', vib=18.0):
    """A wordless voice: a buzzy tone through the resonances of a mouth that changes shape."""
    t = np.arange(L) / SR
    f = f0 * 2 ** (vib / 1200 * np.sin(2 * np.pi * 5.4 * t) * np.clip(t / 0.25, 0, 1) - 0.8 / 12 * np.exp(-t / 0.035))
    ph = 2 * np.pi * np.cumsum(f) / SR
    morph = np.clip(t / (0.45 * L / SR), 0, 1)
    out = np.zeros(L)
    for h in range(1, int(5200 / f0) + 1):
        amp = [sum(a / (1 + ((h * f0 - fc) / (bw * 0.75)) ** 2) for fc, a, bw in VOWELS[v]) / h ** 0.55 for v in (v0, v1)]
        out += (amp[0] * (1 - morph) + amp[1] * morph) * np.sin(h * ph + 0.7 * h)
    return out * shape(L, 0.035, 0.09)


def voice_chops():
    """Short cuts of that voice, as if snipped from a song, drowned in echo."""
    clock('atmos')
    buf = np.zeros(k.N)
    cuts = [(0, 1, 5, 72, 'oo', 'ah'), (0, 7, 2, 76, 'ah', 'ah'), (0, 9, 6, 74, 'ah', 'oo'), (1, 11, 2, 72, 'eh', 'ah'), (1, 13, 3, 69, 'ah', 'oo'),
            (4, 1, 5, 71, 'oo', 'ah'), (4, 7, 2, 76, 'ah', 'ah'), (4, 9, 6, 72, 'ah', 'oo'), (6, 5, 2, 69, 'eh', 'ah'), (6, 7, 2, 71, 'eh', 'ah'), (6, 9, 7, 72, 'oo', 'ah')]
    for b, s, n, m, v0, v1 in cuts:
        put(buf, voice(hz(m), steps(n), v0, v1), at(b, s))
    return room(echo(buf, 6, 0.5, 4, 2400, 0.5), 3, 3.8, 1.1)


def drums_half():
    """Same tempo, half the feel: one kick, one snare, a lot of air."""
    clock('atmos')
    a = pat(K=(1, 8), S=(9,), H=E8, G=(16,))
    b = pat(K=(1, 11), S=(9,), H=E8, G=(6,))
    return bus(beat(10, [a, b, a, b, a, b, a, pat(K=(1, 8), S=(9, 15), H=E8, G=(12, 16))], crash_on=(0,)))


JUNGLE = [
    pat(K=(1, 3, 11, 12), S=(5, 13), G=(8, 10, 16), R=E8),
    pat(K=(1, 3, 11), S=(5, 15), G=(8, 10, 12, 13), R=E8, O=(9,)),
    pat(K=(1, 7, 11), S=(5, 13), G=(4, 8, 10, 15, 16), R=E8),
    pat(K=(1, 3), S=(5, 11, 14), G=(8, 10, 12, 16), R=E8, O=(13,)),
]


def drums_roll():
    """The jungle way: a busy break, cut up and put back in another order, the same four bars twice."""
    clock('atmos')
    return bus(sampled(beat(11, JUNGLE * 2, crash_on=(0,), late=1.25)))


def shredded(seed, bars=8, base=1.0):
    """A break that never settles: every bar is cut differently, down to 64th notes."""
    r = rng(seed)
    buf = np.zeros((k.N, 2))
    kick = lambda b, s, v=1.0: k.place(buf, k.kick(r, v), at(b, s))
    snare = lambda b, s, v=1.0, p=1.0, ghost=False: k.place(buf, k.snare(r, v, p * base, ghost), at(b, s))
    hat = lambda b, s, v=0.8: k.place(buf, k.hat(r, v), at(b, s))
    moves = ['plain', 'fall', 'machine', 'double', 'stop', 'climb', 'stutter', 'plain', 'double', 'fall']
    last = ''
    for b in range(bars):
        for q in range(4):                                   # one decision for each beat
            s0 = 1 + 4 * q
            strong = q in (1, 3)
            move = 'plain' if q == 0 else r.choice([m for m in moves if m != last or m == 'plain'])
            if b % 4 == 3 and q == 3:
                move = 'fall' if b % 8 == 3 else 'stop'
            last = move
            if move == 'plain':
                (snare if strong else kick)(b, s0)
                hat(b, s0 + 2); snare(b, s0 + 3, 0.5, 1.0, True)
                if r.random() < 0.6:
                    kick(b, s0 + 2, 0.85)
            elif move == 'double':
                (snare if strong else kick)(b, s0); kick(b, s0 + 1, 0.8); snare(b, s0 + 2, 0.85); kick(b, s0 + 3, 0.9)
            elif move == 'stutter':                          # the same slice four times
                for i in range(4):
                    (snare if strong else kick)(b, s0 + i, 0.95 - 0.06 * i)
            elif move == 'fall':                             # 32nd notes, each one lower
                for i in range(8):
                    snare(b, s0 + i / 2, 0.80 - 0.02 * i, 1.75 * 0.86 ** i, True)
            elif move == 'climb':
                for i in range(8):
                    snare(b, s0 + i / 2, 0.45 + 0.06 * i, 0.75 * 1.13 ** i, True)
            elif move == 'machine':                          # 64th notes: more a tone than a rhythm
                for i in range(12):
                    snare(b, s0 + i / 4, 0.62, 1.35, True)
                kick(b, s0 + 3)
            elif move == 'stop':                             # a hole, and a snare played backwards into the next beat
                (snare if strong else kick)(b, s0)
                shot = backwards(k.snare(r, 0.9, 0.9 * base))
                k.place(buf, shot, at(b, s0 + 4) - len(shot))
    return buf


def drums_shred():
    clock('atmos')
    return bus(np.tanh(1.8 * shredded(12) / 1.25))


def drums_fadein():
    """The plain beat turned up slowly over four bars: what none of the fifteen measured tracks does."""
    clock('atmos')
    x, _ = sf.read(os.path.join(OUT, 'drums_main.ogg'))
    return x * np.clip(np.arange(k.N) / (4 * k.BAR), 0, 1) ** 1.3


# ---------------------------------------------------------------------- 165: jungle
def jungle_break():
    clock('jungle')
    bars = JUNGLE + JUNGLE[:3] + [pat(K=(1, 3), S=(5, 9, 11, 13, 14, 15, 16), G=(8, 10), R=(1, 3, 5, 7))]
    return bus(sampled(beat(20, bars, crash_on=(0,), late=1.3)))


def jungle_light():
    """The same break with the bottom taken out, for an intro a DJ can mix over."""
    clock('jungle')
    bars = JUNGLE * 2
    return flt(bus(sampled(beat(21, bars, late=1.3))), k.highpass(420, 3))


def jungle_sub():
    """Long notes that slide, answer the kick and leave holes. Written at half the speed of the drums."""
    clock('jungle')
    buf = np.zeros(k.N)
    A, C, D, E, G, low = 33, 36, 38, 28, 31, 28
    for b, s, n, m, to in ((0, 1, 7, A, None), (0, 11, 5, A, C), (1, 3, 9, C, A), (2, 1, 7, A, None), (2, 11, 9, G, low), (3, 9, 5, G, A),
                           (4, 1, 7, A, None), (4, 11, 5, A, C), (5, 3, 9, D, A), (6, 1, 7, A, None), (6, 11, 9, G, low), (7, 9, 6, low, A)):
        L = steps(n)
        put(buf, sub_note(glide(hz(m), hz(to or m), L, 0.55, 0.16), L), at(b, s))
    return flt(buf, k.highpass(26, 2), k.lowpass(420, 2))


def jungle_pad():
    clock('jungle')
    return pads([(1, 4), (7, 4)], seed=22)


def stab(notes, L, fc=1700.0, decay=0.13):
    x = sum(saw(hz(m) * d, L, p) for m in notes for d, p in ((0.997, 0.1), (1.004, 0.6)))
    e = np.exp(-np.arange(L) / SR / decay)
    return swept_lowpass(x / len(notes) / 2, 300 + fc * e) * shape(L, 0.003, 0.03) * e ** 0.6


def jungle_stab():
    """One short chord, thrown into a dub echo. The echo does the work."""
    clock('jungle')
    buf = np.zeros(k.N)
    for b, s, notes in ((0, 7, (57, 60, 64, 67)), (2, 4, (57, 60, 64, 67)), (3, 15, (57, 60, 64, 67)), (4, 7, (55, 59, 62, 65)), (6, 4, (55, 59, 62, 65))):
        put(buf, stab(notes, steps(4)), at(b, s))
    return room(echo(buf, 3, 0.68, 9, 1900, 0.75), 23, 1.8, 0.5)


# ---------------------------------------------------------------------- 170: atmospheric drum and bass
def atmo_break():
    """A real break, but polite: soft edges, few cuts, further back in the room."""
    clock('atmo')
    a = pat(K=(1, 11), S=(5, 13), G=(8, 10), R=E8, H=E16)
    b = pat(K=(1, 3, 11), S=(5, 13), G=(8, 16), R=E8, H=E16)
    x = beat(30, [a, b, a, pat(K=(1, 11), S=(5, 13), G=(8, 10, 15, 16), R=E8, H=E16)] * 2, crash_on=(0,), late=0.8)
    x = bus(x)
    return room(flt(x, k.lowpass(9000, 1), k.bell(3500, -3, 0.8)), 31, 0.9, 0.35)


def atmo_light():
    """Ride, shaker and a brushed snare: time without weight."""
    clock('atmo')
    x = bus(beat(32, [pat(G=(5, 13), R=E8, H=E16)] * 8, late=0.7))
    return room(flt(x, k.highpass(700, 2)), 33, 1.4, 0.5)


LUSH = {'I': ([50, 57, 60, 64, 67, 71, 74], [0.45, 0.8, 0.9, 1.0, 0.9, 0.7, 0.5]),        # D minor 9 with the sixth on top
        'II': ([53, 60, 64, 67, 69, 76], [0.5, 0.8, 1.0, 0.9, 0.9, 0.5]),                  # F major 9
        'III': ([48, 55, 59, 64, 66, 71], [0.45, 0.8, 0.9, 1.0, 0.55, 0.6])}               # C major 7 with a sharp eleventh


def atmo_pad():
    """Long, rich chords: seventh, ninth and more, four bars and then two and two."""
    clock('atmo')
    x = pads([('II', 4), ('I', 2), ('III', 2)], LUSH, seed=34)
    return flt(x, lambda f: 1 + 1.6 * f ** 2 / (f ** 2 + 2400.0 ** 2))


def atmo_bass():
    """Round and slow, under the chord and out of the way."""
    clock('atmo')
    buf = np.zeros(k.N)
    for b, s, n, m in ((0, 1, 14, 29), (1, 11, 6, 36), (2, 1, 14, 29), (3, 11, 5, 28), (4, 1, 14, 38), (5, 11, 6, 33), (6, 1, 14, 36), (7, 11, 6, 28)):
        L = steps(n)
        put(buf, sub_note(np.full(L, hz(m)), L, 1.0, (1.0, 0.32, 0.06), 0.03, 0.12, 1.1), at(b, s))
    return flt(buf, k.highpass(26, 2), k.lowpass(500, 2))


def e_piano(f, L, v=1.0):
    t = np.arange(L) / SR
    tine = 0.9 * np.exp(-t / 0.10) * np.sin(2 * np.pi * 14 * f * t) * v
    body = np.sin(2 * np.pi * f * t + 0.75 * v * np.exp(-t / 0.7) * np.sin(2 * np.pi * f * t) + 0.12 * tine)
    return body * np.exp(-t / 0.9) * shape(L, 0.003, 0.12)


def atmo_keys():
    """An electric piano that says little."""
    clock('atmo')
    buf = np.zeros(k.N)
    for b, s, n, notes in ((0, 5, 12, (64, 67, 72)), (1, 3, 8, (69, 76)), (2, 7, 8, (67, 71)), (3, 1, 14, (64, 67)), (4, 5, 12, (65, 69, 76)), (5, 3, 10, (72, 74)),
                           (6, 5, 10, (67, 71, 78)), (7, 5, 10, (66, 71))):
        for i, m in enumerate(notes):
            put(buf, e_piano(hz(m), steps(n), 0.9), at(b, s + 0.12 * i), 0.9 if i else 0.7)
    return room(echo(buf, 6, 0.45, 4, 2600, 0.45), 35, 2.6, 0.7)


# ---------------------------------------------------------------------- 200: breakcore, the older kind
def core_break(seed):
    clock('core')
    x = np.tanh(2.6 * shredded(seed, base=1.12) / 1.25)
    return bus(x)


def core_sub():
    """A clean sine under the wreckage: it keeps the beat the break has stopped keeping."""
    clock('core')
    buf = np.zeros(k.N)
    for b in range(8):
        root = (33, 33, 29, 29, 38, 38, 28, 28)[b]
        for s, n in ((1, 5), (7, 3), (11, 5)):
            L = steps(n)
            f = hz(root) * (1 + 1.6 * np.exp(-np.arange(L) / SR / 0.012))
            put(buf, sub_note(f, L, 1.8, (1.0, 0.15), 0.002, 0.03, 0.35), at(b, s))
    return flt(buf, k.highpass(28, 2), k.lowpass(500, 2))


def core_strings():
    """A small string section playing something much older than the drums: A minor, F, D minor, E major."""
    clock('core')
    chords = [(0, (45, 57, 64, 72, 76)), (2, (41, 57, 65, 72, 77)), (4, (50, 57, 65, 74, 77)), (6, (40, 56, 64, 71, 80))]
    top = {0: (76, 77), 2: (72, 74), 4: (77, 76), 6: (74, 71)}
    buf = np.zeros(k.N)
    r = rng(41)

    def bowed(f, L):
        t = np.arange(L) / SR
        v = f * 2 ** (13 / 1200 * np.sin(2 * np.pi * r.uniform(5.0, 5.9) * t + r.uniform(0, 6)) * np.clip((t - 0.15) / 0.3, 0, 1))
        return sum(saw(v * 2 ** (c / 1200), L, r.uniform()) for c in (-5, 1, 6)) / 3 * shape(L, 0.07, 0.16)
    for b, notes in chords:
        for m in notes[:-1]:
            put(buf, bowed(hz(m), steps(31)), at(b, 1), 0.55)
        for i, m in enumerate(top[b]):
            put(buf, bowed(hz(m), steps(15.5)), at(b + i, 1), 0.8)
    x = flt(buf, k.highpass(120, 2), k.lowpass(3600, 2), k.bell(480, 3, 0.6), k.bell(1500, -3, 0.7))
    return room(x, 42, 2.4, 0.7)


# ---------------------------------------------------------------------- 140: dubstep
def lazy(r, buf, b, hits, sound, gain, late=0.33):
    """Off-beat sixteenths that lean back a third of a step."""
    for s in hits:
        k.place(buf, sound(r, gain * r.uniform(0.7, 1.0)), at(b, s + (late if int(s) % 2 == 0 else 0)))


def dub_drums(light=False):
    clock('dub')
    r = rng(50)
    buf, wet = np.zeros((k.N, 2)), np.zeros((k.N, 2))
    kicks = [(1, 7), (1,), (1, 7), (1, 14), (1, 7), (1,), (1, 7), (1, 11, 15)]
    hats = [(3, 6, 11, 14), (3, 5, 8, 13, 16), (3, 6, 11, 14), (3, 7, 12, 15)]
    for b in range(8):
        if not light:
            for s in kicks[b]:
                k.place(buf, k.kick(r, 1.0 if s == 1 else 0.7), at(b, s))
            for x in (buf, wet):
                k.place(x, k.snare(r, 0.95, 0.86), at(b, 9))
                k.place(x, clap(r, 0.5), at(b, 9) + 0.006 * SR)
        lazy(r, buf, b, hats[b % 4], k.hat, 0.55)
        rim = k.snare(r, 0.35 if not light else 0.6, 1.9, True)
        for s in ((12.33,) if b % 2 else (4.33, 15)):
            for x in (buf, wet):
                k.place(x, rim, at(b, s))
    if not light:
        k.place(buf, k.crash(r, 0.45), 0)
    tail = mono(flt(k.circ_conv(wet, k.reverb_ir(rng(51), 1.5, 1.4, 0.8, 2.2, 25.0, 8.0)), k.highpass(320, 2)))
    dry = bus(buf)
    if light:
        dry = echo(flt(dry, k.highpass(500, 2)), 6, 0.55, 5, 2200, 0.6)
    return dry + tail * k.rms(dry) / max(k.rms(tail), 1e-9) * (0.55 if not light else 0.9)


def dub_sub():
    """The early kind: a few huge, almost pure notes, and silence between them."""
    clock('dub')
    buf = np.zeros(k.N)
    for b, s, n, m, to in ((0, 1, 11, 33, None), (1, 5, 3, 33, None), (1, 9, 7, 34, 33), (2, 1, 11, 33, None), (3, 7, 9, 28, None),
                           (4, 1, 11, 33, None), (5, 5, 3, 33, None), (5, 9, 7, 34, 33), (6, 1, 11, 31, None), (7, 7, 8, 28, 33)):
        L = steps(n)
        put(buf, sub_note(glide(hz(m), hz(to or m), L, 0.5, 0.12), L, 1.5, (1.0, 0.24, 0.10), 0.012, 0.06), at(b, s))
    return flt(buf, k.highpass(26, 2), k.lowpass(420, 2))


WOBBLE = (4, 8, 2, 8, 4, 12, 2, 16)        # how often the filter opens in each of the eight bars


def dub_wub():
    """The later kind: one note, and the filter does the talking."""
    clock('dub')
    L = k.N
    bar = np.arange(L) // k.BAR
    u = (np.arange(L) % k.BAR) / k.BAR
    root = np.array([hz(m) for m in (33, 33, 34, 33, 33, 33, 31, 33)])[bar]
    rate = np.array(WOBBLE, float)[bar]
    lfo = 0.5 - 0.5 * np.cos(2 * np.pi * rate * u)
    x = saw(root * 2.006, L, 0.2) + saw(root * 1.994, L, 0.7) + 0.8 * square(root, L)
    x = np.tanh(0.9 * x)
    x = swept_lowpass(x, 130 * (2600 / 130) ** (lfo ** 1.2))
    x = np.tanh(1.5 * x)
    sub = np.sin(2 * np.pi * np.cumsum(root) / SR)
    gate = np.ones(L)                       # room for the snare, and a rest at the end of every second bar
    for b in range(8):
        for s, n in ((9, 1.0),) + (((15, 2.0),) if b % 2 else ()):
            a = int(at(b, s))
            gate[a:a + steps(n)] = 0
    gate = np.convolve(np.r_[gate[-300:], gate, gate[:300]], np.hanning(301) / np.hanning(301).sum(), 'same')[300:-300]
    return flt((0.75 * x + 0.7 * sub) * gate, k.highpass(28, 2), k.lowpass(5000, 1))


def dub_pad():
    """One dark chord that never moves, with the half step above the key note in it."""
    clock('dub')
    return flt(pads([('dark', 8)], {'dark': ([45, 52, 57, 58, 64, 72], [0.8, 0.9, 1.0, 0.28, 0.8, 0.45])}, seed=52), k.lowpass(1400, 1))


def dub_stab():
    """An offbeat chord out of reggae, and what the echo makes of it."""
    clock('dub')
    buf = np.zeros(k.N)
    for b, s in ((0, 5), (2, 5), (2, 13), (4, 5), (6, 5), (6, 11)):
        put(buf, stab((57, 60, 64), steps(2.5), 1300, 0.09), at(b, s))
    return room(echo(buf, 6, 0.70, 8, 1500, 0.8), 53, 2.0, 0.5)


def build(name, seed):
    """Eight bars of tension: a snare that doubles, a rising noise, and nothing at all on the last beat."""
    clock(name)
    r = rng(seed)
    buf = np.zeros((k.N, 2))
    for b in range(8):
        every = (4, 4, 4, 4, 2, 2, 1, 0.5)[b]
        s = 1.0 if b > 3 else 5.0 if every == 4 else 1.0
        while s < (13 if b == 7 else 17):
            k.place(buf, k.snare(r, 0.35 + 0.07 * b, 1.0 + 0.05 * b, b > 5), at(b, s))
            s += every if b > 3 else 8
    x = bus(buf)
    noise = np.zeros((k.N, 2))
    L = int(7.75 * k.BAR)
    noise[:L] = k.riser(rng(seed + 1), L)
    n = mono(flt(noise, k.highpass(250, 2)))
    return x + n * 0.75 * np.abs(x).max() / np.abs(n).max()


# ---------------------------------------------------------------------- 140: wave and hardwave
ROOTS = ((1, 33), (6, 29), (3, 36), (7, 31))                      # home, sixth, third, seventh: two bars each


def wave_drums():
    """Trap drums at half speed: one clap in the bar, hats that stumble into rolls."""
    clock('wave')
    r = rng(60)
    buf = np.zeros((k.N, 2))
    kicks = [(1, 8), (1, 4, 11), (1, 8), (1, 7, 12), (1, 8), (1, 4, 11), (1, 8, 14), (1, 6, 11)]
    for b in range(8):
        for s in kicks[b]:
            k.place(buf, k.kick(r, 1.0 if s == 1 else 0.8), at(b, s))
        k.place(buf, clap(r, 0.9), at(b, 9)); k.place(buf, k.snare(r, 0.6, 1.1), at(b, 9))
        hats = list(E8)
        if b % 2:
            hats += [12, 14, 14.5, 15.5, 16, 16.5]                # 32nd notes
        if b % 4 == 2:
            hats += [7 + 2 / 3, 7 + 4 / 3]                          # a triplet
        for s in hats:
            k.place(buf, k.hat(r, r.uniform(0.45, 0.75)), at(b, s), pan=0.2)
        k.place(buf, k.hat(r, 0.35, open_=True), at(b, 15), pan=0.2)
    k.place(buf, k.crash(r, 0.5), 0)
    return bus(buf)


def wave_four():
    """Hardwave: the same bars with a kick on every beat."""
    clock('wave')
    r = rng(61)
    buf = np.zeros((k.N, 2))
    for b in range(8):
        for q in range(4):
            k.place(buf, hard_kick(r, 1.0), at(b, 1 + 4 * q))
            k.place(buf, k.hat(r, 0.6, open_=True), at(b, 3 + 4 * q), pan=0.2)
            if q in (1, 3):
                k.place(buf, clap(r, 0.75), at(b, 1 + 4 * q))
        for s in E16:
            k.place(buf, k.hat(r, r.uniform(0.25, 0.4)), at(b, s), pan=-0.2)
    k.place(buf, k.crash(r, 0.6), 0)
    return bus(buf)


def duck(x, depth=0.8, tau=0.10):
    """Everything steps back when the kick lands, on all four beats."""
    t = (np.arange(k.N) % (k.BAR // 4)) / SR
    return x * (1 - depth * np.exp(-t / tau) * np.clip(t / 0.002, 0, 1))


def wave_reese():
    """Three saws that disagree a little: the slow churning bass called a reese."""
    clock('wave')
    buf = np.zeros(k.N)
    for i, (_, m) in enumerate(ROOTS):
        for b0, s, n in ((2 * i, 1, 20), (2 * i + 1, 7, 9)):
            L = steps(n)
            f = hz(m) * 2
            x = sum(saw(f * 2 ** (c / 1200), L, p) for c, p in ((-14, 0.0), (0, 0.35), (13, 0.7)))
            t = np.arange(L) / L
            x = swept_lowpass(x / 3, 260 + 520 * np.sin(np.pi * t) ** 2) * shape(L, 0.02, 0.09)
            put(buf, x + 0.85 * sub_note(np.full(L, hz(m)), L, 1.0, (1.0, 0.1), 0.02, 0.09), at(b0, s))
    return flt(buf, k.highpass(28, 2), k.lowpass(1800, 1))


def wave_pad():
    clock('wave')
    return pads([(1, 2), (6, 2), (3, 2), (7, 2)], seed=62)


CHORDS = {1: (57, 60, 64, 71), 6: (57, 60, 65, 72), 3: (55, 60, 64, 71), 7: (55, 59, 62, 69)}


def wave_arp():
    """Glassy plucks running up and down the chord, with a long tail."""
    clock('wave')
    buf = np.zeros(k.N)
    order = (0, 2, 1, 3, 2, 1, 3, 2)
    for i, (deg, _) in enumerate(ROOTS):
        for b in (0, 1):
            for j, s in enumerate(E8):
                m = CHORDS[deg][order[j]] + 12
                L = steps(3)
                x = 0.6 * saw(hz(m), L, 0.1) + 0.4 * saw(hz(m) * 1.004, L, 0.5)
                e = np.exp(-np.arange(L) / SR / 0.09)
                put(buf, swept_lowpass(x, 500 + 4200 * e) * e ** 0.5 * shape(L, 0.002, 0.03), at(2 * i + b, s), (1.0, 0.7)[j % 2])
    return room(echo(buf, 3, 0.55, 5, 3600, 0.5), 63, 2.8, 0.8)


def wave_saw():
    """The trance ingredient: chords on stacks of seven detuned saws, ducking under the kick."""
    clock('wave')
    buf = np.zeros(k.N)
    r = rng(64)
    rhythm = ((1, 5), (7, 4), (11, 6))
    for i, (deg, _) in enumerate(ROOTS):
        for b in (0, 1):
            for s, n in rhythm:
                L = steps(n - 0.3)
                for j, m in enumerate(CHORDS[deg]):
                    for c in (-22, -13, -4, 0, 5, 13, 23):
                        put(buf, saw(hz(m + 12) * 2 ** (c / 1200), L, r.uniform()) * shape(L, 0.006, 0.05), at(2 * i + b, s), 0.16 if j < 3 else 0.2)
    x = flt(buf, k.highpass(260, 2), k.lowpass(9000, 1))
    return duck(room(x, 65, 1.8, 0.35), 0.75, 0.09)


def wave_vox():
    clock('wave')
    buf = np.zeros(k.N)
    for b, s, n, m, v0, v1 in ((0, 1, 6, 76, 'oo', 'ah'), (0, 9, 3, 72, 'ah', 'eh'), (0, 13, 4, 71, 'ah', 'oo'), (2, 1, 6, 72, 'oo', 'ah'), (2, 9, 7, 69, 'ah', 'oo'),
                               (4, 1, 6, 76, 'oo', 'ah'), (4, 9, 3, 74, 'ah', 'eh'), (4, 13, 4, 71, 'ah', 'oo'), (6, 1, 5, 71, 'oo', 'ah'), (6, 9, 7, 69, 'ah', 'oo')):
        put(buf, voice(hz(m), steps(n), v0, v1, 22), at(b, s))
    return room(echo(buf, 6, 0.5, 4, 2600, 0.5), 66, 3.4, 1.0)


# ---------------------------------------------------------------------- 140: drift phonk
BELL_TUNE = ((1, 69), (3, 69), (4, 72), (7, 69), (9, 76), (11, 74), (13, 72), (15, 71),
             (17, 69), (19, 69), (20, 72), (23, 67), (25, 69), (28, 65), (31, 64))          # two bars, sixteen steps each


def cowbell(f, L):
    """An 808's cowbell: two square waves that don't quite agree, through a narrow filter."""
    t = np.arange(L) / SR
    x = square(f, L) + square(f * 1.4815, L, 0.3)
    x = k.sig.sosfilt(k._sos('band', [max(f * 0.8, 200), min(f * 5.5, 9000)]), x)
    return x * (0.65 * np.exp(-t / 0.022) + 0.5 * np.exp(-t / 0.16)) * shape(L, 0.001, 0.02)


def phonk_bell(dark=False):
    clock('phonk')
    buf = np.zeros(k.N)
    for b in range(0, 8, 2):
        for s, m in BELL_TUNE:
            up = 12 if b == 6 and s > 24 else 0                    # the last time round ends higher
            put(buf, cowbell(hz(m + up), steps(3)), at(b, s))
    x = np.tanh(2.2 * buf / np.abs(buf).max())
    if dark:
        return room(flt(x, k.lowpass(780, 3)), 70, 2.4, 0.6)
    return room(x, 70, 1.0, 0.22)


def phonk_808():
    """A bass drum's tail, tuned, held and driven until it growls."""
    clock('phonk')
    buf = np.zeros(k.N)
    for b in range(8):
        root = (33, 33, 29, 28)[b % 4]
        for s, n in ((1, 6), (7, 4), (11, 6)):
            L = steps(n)
            f = hz(root) * (1 + 1.2 * np.exp(-np.arange(L) / SR / 0.014))
            put(buf, sub_note(f, L, 1.0, (1.0, 0.1), 0.002, 0.03, 0.55), at(b, s))
    x = np.tanh(6.0 * buf / np.abs(buf).max())
    return flt(x, k.highpass(28, 2), k.lowpass(2600, 2))


def phonk_drums():
    clock('phonk')
    r = rng(71)
    buf = np.zeros((k.N, 2))
    for b in range(8):
        for s in ((1, 7, 11) if b % 2 == 0 else (1, 4, 11, 15)):
            k.place(buf, hard_kick(r, 1.0 if s == 1 else 0.85, 0.20), at(b, s))
        k.place(buf, clap(r, 1.0), at(b, 9)); k.place(buf, k.snare(r, 0.6, 1.2), at(b, 9))
        for s in E8 + (E16 if b % 2 else (14, 16)):
            k.place(buf, k.hat(r, r.uniform(0.45, 0.7)), at(b, s), pan=0.2)
        if b % 4 == 3:
            for s in (15, 15.5, 16, 16.5):
                k.place(buf, k.hat(r, 0.6), at(b, s), pan=0.2)
    k.place(buf, k.crash(r, 0.5), 0)
    return bus(np.tanh(1.8 * buf / 1.25))


def phonk_haze():
    """What a worn cassette leaves behind: a dark choir, hiss and crackle."""
    clock('phonk')
    x = flt(pads([(1, 4), (6, 2), (5, 2)], seed=72), k.lowpass(900, 2))
    r = rng(73)
    hiss = mono(k.render_texture(rng(74)))
    crackle = np.zeros(k.N)
    crackle[r.integers(0, k.N, 260)] = r.uniform(-1, 1, 260)
    crackle = flt(crackle, k.highpass(900, 2), k.lowpass(6000, 2))
    return x + 0.16 * hiss * k.rms(x) / k.rms(hiss) + 0.10 * crackle * k.rms(x) / k.rms(crackle)


# ---------------------------------------------------------------------- everything, and how loud
# (how to make it, the clip already in the lessons that it should be as loud as, decibels more or less)
CLIPS = {
    'tune_bells': (tune_bells, 'bed_b', -1), 'voice_chops': (voice_chops, 'bed_b', -1),
    'drums_half': (drums_half, 'drums_main', -1), 'drums_roll': (drums_roll, 'drums_main', 0), 'drums_shred': (drums_shred, 'drums_main', 0),
    'drums_fadein': (drums_fadein, None, 0),
    'jungle_break': (jungle_break, 'drums_main', 1), 'jungle_light': (jungle_light, 'drums_main', -7), 'jungle_sub': (jungle_sub, 'bass_b', 2),
    'jungle_pad': (jungle_pad, 'bed_b', 0), 'jungle_stab': (jungle_stab, 'bed_b', 0),
    'atmo_break': (atmo_break, 'drums_main', -3), 'atmo_light': (atmo_light, 'drums_main', -10), 'atmo_bass': (atmo_bass, 'bass_b', 0),
    'atmo_pad': (atmo_pad, 'bed_b', 2), 'atmo_keys': (atmo_keys, 'bed_b', -1),
    'core_break_a': (lambda: core_break(40), 'drums_main', 1), 'core_break_b': (lambda: core_break(43), 'drums_main', 1),
    'core_sub': (core_sub, 'bass_b', 0), 'core_strings': (core_strings, 'bed_b', 1),
    'dub_drums': (dub_drums, 'drums_main', -1), 'dub_light': (lambda: dub_drums(True), 'drums_main', -9), 'dub_sub': (dub_sub, 'bass_b', 3),
    'dub_wub': (dub_wub, 'bass_b', 1), 'dub_pad': (dub_pad, 'bed_b', -2), 'dub_stab': (dub_stab, 'bed_b', 0), 'dub_build': (lambda: build('dub', 54), 'drums_main', -4),
    'wave_drums': (wave_drums, 'drums_main', -1), 'wave_four': (wave_four, 'drums_main', 1), 'wave_reese': (wave_reese, 'bass_b', 0),
    'wave_pad': (wave_pad, 'bed_b', 1), 'wave_arp': (wave_arp, 'bed_b', 0), 'wave_saw': (wave_saw, 'bed_b', 4), 'wave_vox': (wave_vox, 'bed_b', 1),
    'phonk_drums': (phonk_drums, 'drums_main', 0), 'phonk_808': (phonk_808, 'bass_b', 1), 'phonk_bell': (phonk_bell, 'bed_b', 3),
    'phonk_bell_dark': (lambda: phonk_bell(True), 'bed_b', -2), 'phonk_haze': (phonk_haze, 'bed_b', -5),
}


def low_level(x):
    """Basses are matched by how much there is below 200 Hz; the ear's own weighting nearly ignores it."""
    X = np.abs(np.fft.rfft(x)) ** 2
    F = np.fft.rfftfreq(len(x), 1 / SR)
    return 10 * np.log10(X[(F > 25) & (F < 200)].sum() * 2) - 20 * np.log10(len(x))


def ceiling(x, top):
    """Round off the tips that would stick out of a mix; everything below 70% of `top` stays as it is."""
    knee = 0.7 * top
    over = np.maximum(np.abs(x) - knee, 0) / (top - knee)
    return np.where(over > 0, np.sign(x) * (knee + (top - knee) * np.tanh(over)), x)


def main():
    only = sys.argv[1:]
    refs = {n: sf.read(os.path.join(OUT, n + '.ogg'))[0] for n in ('drums_main', 'bass_b', 'bed_b')}
    total = 0
    for name, (make, like, more) in CLIPS.items():
        if only and not any(name.startswith(o) for o in only):
            continue
        x = make()
        x = mono(x) - np.mean(x)
        ref = refs.get(like)
        gain = 0.0 if ref is None else (low_level(ref) - low_level(x)) if like == 'bass_b' else (lufs(ref) - lufs(x))
        x = x * 10 ** ((gain + more) / 20)
        peak = np.abs(x).max()
        x = ceiling(x, 0.6 if like in ('drums_main', None) else 0.45)
        assert len(x) == k.N, name
        wav = f'/tmp/{name}.wav'
        sf.write(wav, x, SR, subtype='PCM_24')
        ogg = os.path.join(OUT, name + '.ogg')
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', wav, '-fflags', '+bitexact', '-c:a', 'libvorbis', '-q:a', '4', ogg], check=True)
        os.remove(wav)
        total += os.path.getsize(ogg)
        print(f'{name:<16} {240 * SR / k.BAR:6.1f} BPM  peak {k.db(np.abs(x).max()):6.1f} (was {k.db(peak):5.1f})  {lufs(x):6.1f} LUFS  low {low_level(x):6.1f}  {os.path.getsize(ogg) // 1000} kB', flush=True)
    print(total // 1000, 'kB')


if __name__ == '__main__':
    main()
