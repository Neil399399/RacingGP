#!/usr/bin/env python3
"""Compose and synthesise the menu music, assets/audio/music/menu_theme.ogg (needs numpy and ffmpeg).

An original piece written for this game: no recordings, samples or existing melodies.

    python3 tools/make_menu_music.py [out.ogg|out.wav|out.mp3]

F# minor, 120 BPM, 48 bars (96 s). Everything, reverb and echo tails included, is mixed on a circular
timeline, so the end runs into the start without a seam.

    bars  0-3   intro      pads, arpeggio
          4-11  groove     bass, kick, hats
         12-19  theme      lead melody, snare, staccato strings
         20-27  lift       second melody, higher
         28-35  breakdown  bells, then a snare build
         36-43  theme      full, with octave and harmony
         44-47  outro      back down to the intro
"""
import os
import subprocess
import sys

import numpy as np

SR = 44100
BEAT = SR // 2  # 120 BPM
BAR = 4 * BEAT
BARS = 48
N = BARS * BAR
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio", "music", "menu_theme.ogg")
rng = np.random.default_rng(2026)

# chord: bass note, pad voicing (MIDI)
CHORDS = {
    "F#m": (30, (54, 61, 66, 69)), "D": (38, (50, 57, 66, 69)), "A": (33, (57, 61, 64, 69)),
    "Bm": (35, (54, 59, 62, 66)), "E": (28, (52, 59, 64, 68)), "C#": (37, (53, 56, 61, 68)),
    "C#sus": (37, (54, 56, 61, 68)),
}
THEME_CHORDS = "F#m F#m D A Bm D E C#".split()
LIFT_CHORDS = "D E F#m A D E C#sus C#".split()
BREAK_CHORDS = "Bm F#m D A Bm D C#sus C#".split()
SONG = "F#m F#m D E".split() + THEME_CHORDS * 2 + LIFT_CHORDS + BREAK_CHORDS + THEME_CHORDS + "F#m D E C#".split()
assert len(SONG) == BARS
GROOVE, THEME, LIFT, BREAK, FINAL, OUTRO = 4, 12, 20, 28, 36, 44

# melodies: per bar, (beat, length in beats, MIDI note)
THEME_TUNE = [
    [(0, 1.5, 73), (1.5, .5, 69), (2, 1, 71), (3, 1, 69)],
    [(0, 3, 66), (3, .5, 68), (3.5, .5, 69)],
    [(0, 1.5, 74), (1.5, .5, 73), (2, 1, 69), (3, 1, 66)],
    [(0, 3, 73), (3, .5, 71), (3.5, .5, 69)],
    [(0, 1.5, 71), (1.5, .5, 74), (2, 1, 78), (3, 1, 76)],
    [(0, 2, 74), (2, 1, 73), (3, 1, 69)],
    [(0, 1.5, 71), (1.5, .5, 73), (2, 2, 76)],
    [(0, 3, 77), (3, 1, 73)],
]
LIFT_TUNE = [
    [(0, 1, 78), (1, .5, 76), (1.5, 1.5, 74), (3, 1, 69)],
    [(0, 1.5, 71), (1.5, .5, 73), (2, 2, 76)],
    [(0, 1, 81), (1, .5, 80), (1.5, 1.5, 78), (3, 1, 73)],
    [(0, 3, 76), (3, 1, 73)],
    [(0, 1, 78), (1, .5, 81), (1.5, 1.5, 78), (3, 1, 74)],
    [(0, 1.5, 76), (1.5, .5, 78), (2, 2, 80)],
    [(0, 3, 80), (3, 1, 78)],
    [(0, 2, 77), (2, 1, 73), (3, 1, 68)],
]
SCALE = [6, 8, 9, 11, 1, 2, 4]  # F# natural minor, pitch classes


def hz(note):
    return 440.0 * 2 ** ((note - 69) / 12)


def saw(freq, n, phase=0.0):
    """Band-limited sawtooth (polyBLEP); freq is a number or an array of n values."""
    dt = np.broadcast_to(np.asarray(freq, float) / SR, n)
    p = (phase + np.cumsum(dt)) % 1.0
    out = 2 * p - 1
    lo, hi = p < dt, p > 1 - dt
    x = p[lo] / dt[lo]
    out[lo] -= 2 * x - x * x - 1
    x = (p[hi] - 1) / dt[hi]
    out[hi] -= x * x + 2 * x + 1
    return out


def supersaw(note, n, cents, vibrato=None):
    f = hz(note) * (1 if vibrato is None else vibrato)
    return sum(saw(f * 2 ** (c / 1200), n, rng.random()) for c in cents) / len(cents)


def env(n, attack, release, decay=None, sustain=1.0):
    """Attack, optional exponential decay to a sustain level, linear release within n samples."""
    t = np.arange(n) / SR
    e = np.minimum(1, t / attack)
    if decay:
        e *= sustain + (1 - sustain) * np.exp(-t / decay)
    return e * np.clip((n / SR - t) / release, 0, 1)


def filt(x, low=None, high=None, order=2):
    """Butterworth-shaped magnitude, zero phase, circular."""
    f = np.fft.rfftfreq(x.shape[-1], 1 / SR)
    g = np.ones_like(f)
    if low:
        g /= np.sqrt(1 + (f / low) ** (2 * order))
    if high:
        g *= 1 - 1 / np.sqrt(1 + (f / high) ** (2 * order))
    return np.fft.irfft(np.fft.rfft(x) * g, x.shape[-1])


def track():
    return np.zeros((2, N))


def add(dst, beat, sig, gain=1.0, pan=0.0):
    """Mix sig (mono or stereo) at a beat, wrapping past the end."""
    i = int(round(beat * BEAT)) % N
    a = (pan + 1) * np.pi / 4
    sig = np.stack([sig * np.cos(a), sig * np.sin(a)]) if sig.ndim == 1 else sig * 0.707
    head = min(sig.shape[1], N - i)
    dst[:, i:i + head] += gain * sig[:, :head]
    if head < sig.shape[1]:
        dst[:, :sig.shape[1] - head] += gain * sig[:, head:]


def beats(n):
    return int(n * BEAT)


def ramp(points):
    """Automation curve over the song from (bar, value) points."""
    b, v = zip(*points)
    return np.interp(np.arange(N) / BAR, b, v)


# ------------------------------------------------------------------ instruments

def pads():
    out = track()
    n = beats(4) + int(0.5 * SR)
    for bar, name in enumerate(SONG):
        for note in CHORDS[name][1]:
            e = env(n, 0.35, 0.6)
            sig = np.stack([supersaw(note, n, c) for c in ((-11, -3, 6), (-7, 4, 12))]) * e
            add(out, bar * 4, sig, 0.25)
    dark, bright = filt(out, low=700, high=110), filt(out, low=3200, high=110)
    k = ramp([(0, .1), (4, .25), (12, .5), (20, .8), (28, .1), (32, .2), (36, 1), (44, .7), (48, .1)])
    return dark * (1 - k) + bright * k


def arp():
    out = track()
    shape = [0, 2, 3, 1, 4, 3, 2, 5, 1, 3, 4, 2, 5, 4, 3, 2]
    for bar, name in enumerate(SONG):
        v = CHORDS[name][1]
        notes = [x + 12 for x in v[1:]] + [x + 24 for x in v[1:]]
        for s in range(16):
            n = int(0.32 * SR)
            note = notes[shape[s] % len(notes)]
            t = np.arange(n) / SR
            sig = supersaw(note, n, (-5, 5)) * np.exp(-t / 0.07) + 0.5 * np.sin(2 * np.pi * hz(note) * t) * np.exp(-t / 0.12)
            add(out, bar * 4 + s / 4, sig * env(n, 0.002, 0.05), 0.5 if s % 4 else 0.7, 0.55 * np.sin(s * 2.4))
    out = filt(out, low=3600, high=250)
    echo = out.copy()
    for i in range(1, 5):  # ping-pong, dotted eighths
        echo += 0.42 ** i * np.roll(out[::-1] if i % 2 else out, int(i * 0.75 * BEAT), axis=1)
    return echo * ramp([(0, .75), (4, .8), (12, .5), (28, .45), (29, .85), (36, .5), (44, .6), (48, .75)])


def bass():
    out, sub = track(), track()
    for bar in range(GROOVE, BARS - 2):
        root = CHORDS[SONG[bar]][0]
        if BREAK <= bar < BREAK + 4:
            continue
        for s in range(8):
            n = beats(0.46)
            t = np.arange(n) / SR
            note = root + (12 if s in (3, 6) and bar >= THEME else 0)
            sig = supersaw(note + 12, n, (-6, 6)) * np.exp(-t / 0.13) + 0.7 * supersaw(note, n, (0,)) * np.exp(-t / 0.2)
            add(out, bar * 4 + s / 2, sig * env(n, 0.003, 0.03), 0.8)
            add(sub, bar * 4 + s / 2, np.sin(2 * np.pi * hz(root if root > 32 else root + 12) * t) * env(n, 0.006, 0.05), 0.5)
    return np.tanh(1.6 * filt(out, low=1100)) * 0.7 + filt(sub, low=220)


def strings():
    """Short off-beat chords: 3+3+2+3+3+2 sixteenths."""
    out = track()
    for bar in list(range(THEME, BREAK)) + list(range(FINAL, OUTRO)):
        for step in (0, 3, 6, 8, 11, 14):
            n = int(0.2 * SR)
            for i, note in enumerate(CHORDS[SONG[bar]][1][1:]):
                add(out, bar * 4 + step / 4, supersaw(note + 12, n, (-9, 0, 8)) * env(n, 0.008, 0.08, 0.08, 0.2), 0.42, (i - 1) * 0.6)
    return filt(out, low=4200, high=260)


def lead_note(note, length):
    n = beats(length * 0.96) + int(0.06 * SR)
    t = np.arange(n) / SR
    vib = 1 + 0.004 * np.sin(2 * np.pi * 5.3 * t) * np.clip((t - 0.25) / 0.3, 0, 1)
    slide = 2 ** (-0.5 / 12 * np.exp(-t / 0.018))
    e = env(n, 0.018, 0.07, 0.5, 0.75)
    a = supersaw(note, n, (-8, 0, 7), vib * slide)
    b = supersaw(note - 12, n, (-4, 5), vib * slide)
    return (a + 0.55 * b) * e


def third_below(note):
    i = SCALE.index(note % 12) if note % 12 in SCALE else SCALE.index((note - 1) % 12)
    want = SCALE[(i - 2) % 7]
    return next(n for n in range(note - 1, note - 6, -1) if n % 12 == want)


def lead():
    out = track()
    for start, tune, full in ((THEME, THEME_TUNE, False), (LIFT, LIFT_TUNE, False), (FINAL, THEME_TUNE, True)):
        for bar, notes in enumerate(tune):
            for beat, length, note in notes:
                at = (start + bar) * 4 + beat
                add(out, at, lead_note(note, length), 0.9)
                if full:
                    add(out, at, lead_note(note + 12, length), 0.38, -0.3)
                if (full or tune is LIFT_TUNE) and not (bar >= 6 and SONG[start + bar].startswith("C#")) and note % 12 in SCALE:
                    add(out, at, lead_note(third_below(note), length), 0.42, 0.4)
    out = filt(out, low=4800, high=180)
    return out + 0.22 * np.roll(out[::-1], int(0.75 * BEAT), axis=1) + 0.1 * np.roll(out, int(1.5 * BEAT), axis=1)


def bells():
    """Theme fragment over the breakdown."""
    out = track()
    frag = [[(0, 2, 78), (2, 2, 74)], [(0, 3, 73), (3, 1, 69)], [(0, 2, 74), (2, 1, 73), (3, 1, 69)], [(0, 4, 76)],
            [(0, 2, 78), (2, 2, 83)], [(0, 3, 81), (3, 1, 78)], [(0, 4, 80)], [(0, 4, 77)]]
    for bar, notes in enumerate(frag):
        for beat, _, note in notes:
            n = int(2.4 * SR)
            t = np.arange(n) / SR
            f = hz(note + 12 if bar >= 4 else note)
            mod = np.sin(2 * np.pi * f * 3.5 * t) * 1.6 * np.exp(-t / 0.25)
            sig = np.sin(2 * np.pi * f * t + mod) * np.exp(-t / 0.7) * env(n, 0.002, 0.3)
            add(out, (BREAK + bar) * 4 + beat, sig, 0.6, 0.25 * (-1) ** int(beat))
    return out


# ------------------------------------------------------------------ drums

def noise(sec, low=None, high=None):
    return filt(rng.standard_normal(int(sec * SR)), low, high)


def drums():
    kicks, out = track(), track()
    t = np.arange(int(0.4 * SR)) / SR
    kick = np.sin(2 * np.pi * (47 * t + 6.5 * (1 - np.exp(-t / 0.028)))) * np.exp(-t / 0.13)
    kick[:300] += 0.3 * noise(300 / SR, high=1500) * np.linspace(1, 0, 300)
    kick *= env(t.size, 0.001, 0.05)
    ts = np.arange(int(0.35 * SR)) / SR
    snare = 0.55 * noise(0.35, low=9000, high=900) * np.exp(-ts / 0.085) + 0.7 * np.sin(2 * np.pi * (185 * ts + 1.5 * (1 - np.exp(-ts / 0.02)))) * np.exp(-ts / 0.07)
    th = np.arange(int(0.25 * SR)) / SR
    hat, open_hat = noise(0.25, high=8000) * np.exp(-th / 0.022), noise(0.25, high=7500) * np.exp(-th / 0.09)
    crash = noise(2.5, high=4500) * np.exp(-np.arange(int(2.5 * SR)) / SR / 0.7) * env(int(2.5 * SR), 0.002, 0.3)

    for bar in range(GROOVE, BARS - 2):
        full = THEME <= bar < BREAK or FINAL <= bar < OUTRO
        if BREAK <= bar < BREAK + 4:
            continue
        for b in range(4):
            if bar < FINAL - 1 or bar >= FINAL or b < 2:  # half a bar of air before the last theme
                add(kicks, bar * 4 + b, kick, 1.0)
            if bar >= BREAK and bar < FINAL:
                continue
            if full and b % 2:
                add(out, bar * 4 + b, snare, 0.75)
            add(out, bar * 4 + b + 0.5, open_hat, 0.2, 0.2)
        for s in range(16):
            if (full or bar >= GROOVE + 4) and not BREAK <= bar < FINAL:
                add(out, bar * 4 + s / 4, hat, (0.24, 0.1, 0.17, 0.1)[s % 4], -0.25)
        if full and bar % 4 == 3:  # fill
            for i, s in enumerate((13, 14, 15)):
                add(out, bar * 4 + s / 4, snare, 0.35 + 0.12 * i)
    for bar in (THEME, LIFT, FINAL, OUTRO):
        add(out, bar * 4, np.stack([crash, np.roll(crash, 37)]), 0.4)
    # build: snare quarters, eighths, sixteenths
    for bar, div in ((32, 1), (33, 1), (34, 2), (35, 4)):
        for s in range(4 * div):
            p = (bar - 32 + s / (4 * div)) / 4
            add(out, bar * 4 + s / div, snare, 0.12 + 0.5 * p * p)
    # noise risers into the big sections
    for end, bars in ((THEME, 2), (LIFT, 1), (FINAL, 4)):
        n = bars * BAR
        k = np.linspace(0, 1, n)
        x = rng.standard_normal((2, n))
        add(out, end * 4 - bars * 4, filt(x, low=1800, high=400) * (1 - k) * k ** 2 + filt(x, high=3500) * k ** 3, 0.2)
    return kicks, out


def reverb(x, seconds, low):
    n = int(seconds * 1.5 * SR)
    t = np.arange(n) / SR
    ir = rng.standard_normal((2, n)) * np.exp(-6.9 * t / seconds) * np.clip(t / 0.02, 0, 1)
    ir /= np.sqrt((ir ** 2).sum(axis=1, keepdims=True))
    wet = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir, N), N)
    return filt(wet, low=low, high=200)


def compose():
    kicks, perc = drums()
    # everything tonal ducks under the kick
    hit = np.zeros(N)
    for bar in range(GROOVE, BARS - 2):
        if not BREAK <= bar < BREAK + 4:
            hit[bar * BAR:(bar + 1) * BAR:BEAT] = 1
    t = np.arange(BEAT) / SR
    shape = np.exp(-t / 0.09) * np.clip(t / 0.004, 0, 1)
    duck = np.fft.irfft(np.fft.rfft(hit) * np.fft.rfft(shape, N), N)

    pad, ar, ba, st, le, be = pads(), arp(), bass(), strings(), lead(), bells()
    send = 0.5 * pad + 0.5 * ar + 0.45 * st + 0.4 * le + 0.8 * be + 0.12 * perc
    mix = (0.75 * pad * (1 - 0.6 * duck) + 0.42 * ar * (1 - 0.25 * duck) + 0.62 * ba * (1 - 0.7 * duck)
           + 0.55 * st * (1 - 0.3 * duck) + 0.62 * le + 0.4 * be + 0.85 * kicks + 0.6 * perc
           + 0.32 * reverb(send, 2.6, 5500) * (1 - 0.35 * duck))
    mix = filt(mix, high=28)
    mix /= np.sqrt((mix[:, THEME * BAR:LIFT * BAR] ** 2).mean())
    return 0.89 * np.tanh(0.30 * mix)  # glue and peak control


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else OUT
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    pcm = (compose().T * 32767).round().astype("<i2").tobytes()
    codec = {".ogg": ["-c:a", "libvorbis", "-q:a", "5"], ".mp3": ["-b:a", "192k"]}.get(os.path.splitext(out)[1], [])
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "2", "-i", "-",
                    "-metadata", "title=RacingGP menu theme", *codec, out], input=pcm, check=True)
    print("wrote", out)


if __name__ == "__main__":
    main()
