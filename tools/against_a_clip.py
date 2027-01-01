#!/usr/bin/env python3
"""Measures one of our sounds against a recording of the real one.

    godot --headless -s tools/play_sound.gd -- "Storm Lead" 40 136 /tmp/ours.wav
    python3 tools/against_a_clip.py clip.wav /tmp/ours.wav 136

The clip: that sound alone, no drums, and it starts with at least four fast,
equal notes on one key (sixteenths at the given tempo). Turn an mp3 into a WAV
first: ffmpeg -i clip.mp3 -ar 44100 clip.wav. Keep other people's recordings
out of the repository.

Octave first: a wrong one makes every other number meaningless. Tone is the
average difference over thirds of an octave, loud ones counting more: below 2 dB
is hard to tell apart, above 5 is another sound. The numbers say how close a
sound is, not whether it is good."""
import sys
import numpy as np
from scipy.io import wavfile

RATE = 44100


def load(path):
    rate, x = wavfile.read(path)
    assert rate == RATE, "44.1 kHz, please"
    x = x / 32768.0
    return x if x.ndim == 2 else np.stack([x, x], axis=1)


def rms(x):
    return np.sqrt(np.mean(np.square(x)))


def strongest(x):
    s = np.abs(np.fft.rfft(x * np.hanning(len(x)), 1 << 17))
    return np.fft.rfftfreq(1 << 17, 1 / RATE)[s.argmax()]


def thirds(notes):
    s = sum(np.abs(np.fft.rfft(x * np.hanning(len(x)), 1 << 16)) ** 2 for x in notes)
    f = np.fft.rfftfreq(1 << 16, 1 / RATE)
    mid = 1000 * 2 ** (np.arange(-11, 13) / 3)
    band = np.array([s[(f >= m * 2 ** (-1 / 6)) & (f < m * 2 ** (1 / 6))].sum() for m in mid])
    return 10 * np.log10(band / band.sum() + 1e-9)


def measure(x, step, which):
    mid, side = x.mean(axis=1), (x[:, 0] - x[:, 1]) / 2
    power = np.convolve(mid * mid, np.ones(64) / 64, "same")
    begin = int(np.argmax(power > power.max() * 0.05))
    starts = [begin + int(i * step * RATE) for i in which]
    skip, long = int(0.006 * RATE), int(step * 0.5 * RATE)
    notes = [mid[a + skip:][:long] for a in starts]
    body = np.sqrt(np.mean([rms(n) ** 2 for n in notes]))
    after = [mid[a + int(step * 0.84 * RATE):a + int(step * 0.96 * RATE)] for a in starts]
    alike = [max(np.corrcoef(notes[0], mid[a + skip + q:][:long])[0, 1] for q in range(-30, 31)) for a in starts[1:]]
    return {
        "strongest": float(np.median([strongest(n) for n in notes])),
        "tone": thirds(notes),
        "alike": float(np.median(alike)),
        "room": 20 * np.log10(np.sqrt(np.mean([rms(a) ** 2 for a in after])) / body + 1e-6),
        "width": 20 * np.log10(np.sqrt(np.mean([rms(side[a + skip:][:long]) ** 2 for a in starts])) / body + 1e-6),
    }


def main():
    step = 15.0 / float(sys.argv[3])
    clip, ours = measure(load(sys.argv[1]), step, range(4)), measure(load(sys.argv[2]), step, range(2, 10))
    weight = 10 ** (clip["tone"] / 20)
    tone = np.sqrt(np.sum(weight / weight.sum() * (np.maximum(ours["tone"], -45) - np.maximum(clip["tone"], -45)) ** 2))
    print("                                clip     ours")
    print("strongest tone              %7.0f  %7.0f Hz   %+.2f octaves" % (clip["strongest"], ours["strongest"], np.log2(ours["strongest"] / clip["strongest"])))
    print("equal notes sound alike     %7.2f  %7.2f      1 is exactly alike" % (clip["alike"], ours["alike"]))
    print("room between the notes      %7.0f  %7.0f dB" % (clip["room"], ours["room"]))
    print("left and right differ       %7.0f  %7.0f dB" % (clip["width"], ours["width"]))
    print("tone: %.1f dB apart on average" % tone)


if __name__ == "__main__":
    main()
