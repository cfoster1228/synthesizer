#!/usr/bin/env python3
"""
Renders the clips that the "Talk about sound" lessons compare: the racer's music test kit, and
versions of it with one thing changed. Everything is synthesized; nothing is sampled from any recording.

    python tools/lesson_audio/render.py          # writes lessons/audio/*.ogg

Every clip is 8 bars, mono, and matched in loudness to the plain version it is compared with, so that
"louder" is never the reason one seems better. Needs numpy, scipy, soundfile, pyloudnorm and ffmpeg.
"""
import os
import subprocess
import sys

import numpy as np
import pyloudnorm as pyln
import soundfile as sf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_kit as k

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', '..', 'lessons', 'audio')
N, SR, BAR = k.N, k.SR, k.BAR
rng = lambda i: np.random.default_rng(k.SEED + i)


def lufs(x):
    y = np.concatenate([x, x])
    return pyln.Meter(SR).integrated_loudness(y)


def match(x, ref):
    return x * 10 ** ((lufs(ref) - lufs(x)) / 20)


def mono(x):
    return x.mean(axis=1) if x.ndim == 2 else x


def chords(notes):
    """The bed of loop b again, with other notes in its two chords."""
    keep = dict(k.PAD)
    k.PAD.update(notes)
    try:
        return mono(k.render_bed(rng(10 + ord('b')), 'b'))
    finally:
        k.PAD.update(keep)


def stiff_drums():
    """The same beat with every hit alike: no ghost notes, no swing, no variation, the exact grid."""
    buf = np.zeros((N, 2))
    kick, snare, ride = k.kick(rng(1)), k.snare(rng(2), 0.92), k.ride(rng(3), 0.40)
    for bar in range(8):
        for s in (1, 11):
            k.place(buf, kick, bar * BAR + (s - 1) * k.STEP)
        for s in (5, 13):
            k.place(buf, snare, bar * BAR + (s - 1) * k.STEP)
        for s in k.E8:
            k.place(buf, ride, bar * BAR + (s - 1) * k.STEP, pan=0.30)
    return k.drum_bus(rng(99), buf)


def soft_drums(ms=45.0):
    """The same performance with the front edge taken off every hit: each one swells in instead of striking."""
    keep = k.place
    ramp = lambda L: np.minimum(np.arange(L) / (ms * SR / 1000.0), 1.0) ** 1.5
    k.place = lambda buf, shot, *a, **kw: keep(buf, shot * ramp(len(shot))[:, None], *a, **kw)
    try:
        return k.drum_bus(rng(99), k.render_drums(rng(31), 'drums_main'))
    finally:
        k.place = keep


def wub(x):
    """A growling bass whose filter opens and shuts on every eighth note."""
    t = np.arange(N) / BAR
    lfo = 0.5 - 0.5 * np.cos(2 * np.pi * 8 * t)
    dark, open_ = k.circ_filter(x, k.lowpass(110, 3)), k.circ_filter(x, k.lowpass(1500, 2))
    return dark * (1 - lfo) + 1.6 * open_ * lfo


def growl_bass():
    """Two detuned saws an octave above the sub: the sound jungle calls a reese."""
    t = np.arange(N) / SR
    sub = mono(k.render_bass(rng(20), 'b'))
    out = np.zeros(N)
    env = k.bass_envelope()
    for step, b0, n in ((6, 0, 4), (1, 4, 4)):
        f = k.midi_hz(k.BASS[step] + 12)
        x = np.zeros(N)
        for d in (-0.9, 0.0, 1.1):
            for h in range(1, 28):
                x += np.sin(2 * np.pi * (f + d) * h * t + h * d) / h
        gate = np.zeros(N); gate[b0 * BAR:(b0 + n) * BAR] = 1
        out += x * gate * env
    out = np.tanh(0.9 * out)
    return sub, out


def main():
    os.makedirs(OUT, exist_ok=True)
    stems, _ = k.level_stems(k.render_all())
    c = {}
    for n in ('bed_a', 'bed_b', 'bed_d', 'bass_a', 'bass_b', 'bass_d', 'drums_light', 'drums_main', 'drums_dense', 'drums_fills', 'drums_dropouts',
              'fx_riser', 'fx_impact', 'texture_air'):
        c[n] = mono(stems[n])
    c['texture_air'] = c['texture_air'] * 10 ** (12 / 20)          # up from "barely there", so that a phone shows it
    bed, dr, ba = c['bed_b'], c['drums_main'], c['bass_b']
    flt = lambda x, *g: k.circ_filter(x, k.chain(*g))

    # chords
    fifths = {6: ([53, 60, 65, 72], [.7, 1, 1, .7]), 1: ([45, 52, 57, 64, 69], [.4, .7, 1, 1, .7])}
    triads = {6: ([53, 57, 60, 65, 69], [.6, .9, 1, 1, .6]), 1: ([45, 52, 57, 60, 64, 69], [.3, .55, .9, 1, 1, .6])}
    c['bed_hollow'] = match(chords(fifths), bed)
    c['bed_plain'] = match(chords(triads), bed)
    # tone
    c['bed_dark'] = match(flt(bed, k.lowpass(650, 2)), bed)
    c['bed_bright'] = match(flt(bed, lambda f: 1 + 7 * f ** 2 / (f ** 2 + 2600.0 ** 2)), bed)
    c['bed_muddy'] = match(flt(bed, k.bell(280, 13, 0.55)), bed)
    c['drums_harsh'] = match(flt(dr, k.bell(3600, 11, 0.45)), dr)
    # space
    hall = k.reverb_ir(rng(7), 2.6, 2.4, 1.4, 4.0, predelay_ms=40.0, onset_ms=20.0)
    wet = mono(flt(k.circ_conv(dr, hall), k.highpass(150, 2)))
    c['drums_far'] = match(0.18 * dr + wet * k.rms(dr) / k.rms(wet), dr)
    # width: the two sides of the stereo bed, one for each of two tape tracks
    c['bed_left'], c['bed_right'] = stems['bed_b'][:, 0], stems['bed_b'][:, 1]
    # edges
    c['drums_stiff'] = match(mono(stiff_drums()), dr)
    c['drums_soft'] = match(mono(soft_drums()), dr)
    c['drums_crushed'] = match(np.round(np.tanh(9 * dr / np.abs(dr).max()) * 7) / 7, dr)
    # bass
    sub, saws = growl_bass()
    saws = saws * k.rms(sub) / k.rms(saws)
    g = 0.75 * sub + 0.8 * flt(saws, k.highpass(70), k.lowpass(1100, 2))
    c['bass_growl'] = match(g, ba)
    c['bass_wub'] = match(0.8 * sub + 1.2 * flt(wub(saws), k.highpass(60)), ba)
    # one bed loop giving way to another halfway: cut, and crossfaded
    a, b = c['bed_a'], c['bed_b']
    half = 4 * BAR
    cut = np.concatenate([a[:half], b[:half]])
    x = np.arange(N) - half
    f = np.clip(x / (0.5 * BAR) + 0.5, 0, 1)
    c['bed_cut'] = cut
    c['bed_crossfade'] = a * np.cos(f * np.pi / 2) + np.roll(b, half) * np.sin(f * np.pi / 2)

    total = 0
    for n, x in sorted(c.items()):
        assert len(x) == N, n
        x = x * 10 ** (2 / 20)
        pk = np.abs(x).max()
        assert pk < 0.98, (n, pk)
        wav = f'/tmp/{n}.wav'
        sf.write(wav, x, SR, subtype='PCM_24')
        ogg = os.path.join(OUT, n + '.ogg')
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', wav, '-fflags', '+bitexact', '-c:a', 'libvorbis', '-q:a', '4', ogg], check=True)
        os.remove(wav)
        total += os.path.getsize(ogg)
        X = np.abs(np.fft.rfft(x)) ** 2; F = np.fft.rfftfreq(N, 1 / SR)
        share = [10 * np.log10(X[(F >= lo) & (F < hi)].sum() / X.sum() + 1e-9) for lo, hi in ((20, 120), (120, 500), (500, 2000), (2000, 6000), (6000, 16000))]
        print(f'{n:<16} peak {k.db(pk):6.1f}  {lufs(x):6.1f} LUFS  bands ' + ' '.join(f'{s:6.1f}' for s in share))
    print(len(c), 'clips,', total // 1000, 'kB')


if __name__ == '__main__':
    main()
