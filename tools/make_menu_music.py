#!/usr/bin/env python3
"""Compose and synthesise the menu music in assets/audio/music/ (needs numpy and ffmpeg).

Two original pieces written for this game: no recordings, samples or existing melodies.

    python3 tools/make_menu_music.py                    # both, as .ogg
    python3 tools/make_menu_music.py redline out.mp3    # one, to a file of your choice

    redline   G minor, 142.5 BPM: driving, distorted guitars and a synth lead
    podium    A major, 120 BPM: cinematic, with drum ensemble, string ostinato and brass

Everything, reverb and echo tails included, is mixed on a circular timeline, so the end of a song runs
into its start without a seam.
"""
import os
import subprocess
import sys

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio", "music")
rng = np.random.default_rng(2026)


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


def noise(sec, low=None, high=None):
    return filt(rng.standard_normal(int(sec * SR)), low, high)


def decay(n, tau):
    return np.exp(-np.arange(n) / SR / tau)


class Song:
    """Timeline in bars of 4/4 and the instruments that play on it."""

    def __init__(self, beat, chords, voicings, scale):
        self.beat = beat  # samples
        self.bar = 4 * beat
        self.chords = chords  # one name per bar
        self.voicings = voicings  # name: (bass note, pad notes)
        self.scale = scale  # pitch classes
        self.bars = len(chords)
        self.n = self.bars * self.bar

    def track(self):
        return np.zeros((2, self.n))

    def add(self, dst, bar, beat, sig, gain=1.0, pan=0.0):
        """Mix sig (mono or stereo) at a position, wrapping past the end."""
        i = int(round((bar * 4 + beat) * self.beat)) % self.n
        a = (pan + 1) * np.pi / 4
        sig = np.stack([sig * np.cos(a), sig * np.sin(a)]) if sig.ndim == 1 else sig * 0.707
        head = min(sig.shape[1], self.n - i)
        dst[:, i:i + head] += gain * sig[:, :head]
        if head < sig.shape[1]:
            dst[:, :sig.shape[1] - head] += gain * sig[:, head:]

    def ramp(self, *points):
        """Automation curve from (bar, value) points."""
        b, v = zip(*points)
        return np.interp(np.arange(self.n) / self.bar, b, v)

    def echo(self, x, beats, amount, repeats=4):
        """Ping-pong delay."""
        out = x.copy()
        for i in range(1, repeats + 1):
            out += amount ** i * np.roll(x[::-1] if i % 2 else x, int(i * beats * self.beat), axis=1)
        return out

    def reverb(self, x, seconds, low):
        n = int(seconds * 1.5 * SR)
        t = np.arange(n) / SR
        ir = rng.standard_normal((2, n)) * np.exp(-6.9 * t / seconds) * np.clip(t / 0.02, 0, 1)
        ir /= np.sqrt((ir ** 2).sum(axis=1, keepdims=True))
        wet = np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir, self.n), self.n)
        return filt(wet, low=low, high=200)

    def duck(self, kicks, tau):
        """0..1 envelope that dips everything else under the given (bar, beat) kicks."""
        hit = np.zeros(self.n)
        for bar, beat in kicks:
            hit[int((bar * 4 + beat) * self.beat)] = 1
        t = np.arange(self.beat) / SR
        shape = np.exp(-t / tau) * np.clip(t / 0.004, 0, 1)
        return np.fft.irfft(np.fft.rfft(hit) * np.fft.rfft(shape, self.n), self.n)

    # -------------------------------------------------------------- instruments

    def pads(self, low, bright, amount):
        """amount: automation of the bright layer over the dark one."""
        out = self.track()
        n = self.bar + int(0.5 * SR)
        e = env(n, 0.3, 0.6)
        for bar, name in enumerate(self.chords):
            for note in self.voicings[name][1]:
                self.add(out, bar, 0, np.stack([supersaw(note, n, c) for c in ((-11, -3, 6), (-7, 4, 12))]) * e, 0.25)
        return filt(out, low=low, high=110) * (1 - amount) + filt(out, low=bright, high=110) * amount

    def plucks(self, shape, low, tau):
        """Sixteenth-note arpeggio; shape = index into the chord per step, None = rest."""
        out = self.track()
        n = int(0.35 * SR)
        t = np.arange(n) / SR
        for bar, name in enumerate(self.chords):
            v = self.voicings[name][1]
            notes = [x + 12 for x in v[1:]] + [x + 24 for x in v[1:]]
            for s, k in enumerate(shape):
                if k is None:
                    continue
                note = notes[k % len(notes)]
                sig = supersaw(note, n, (-5, 5)) * np.exp(-t / tau) + 0.5 * np.sin(2 * np.pi * hz(note) * t) * np.exp(-t / tau / 1.7)
                self.add(out, bar, s / 4, sig * env(n, 0.002, 0.05), 0.5 if s % 4 else 0.7, 0.55 * np.sin(s * 2.4))
        return self.echo(filt(out, low=low, high=250), 0.75, 0.42)

    def bass(self, bars, rhythm, low, sub):
        """rhythm: (beat, length, semitones above the root)."""
        out, deep = self.track(), self.track()
        for bar in bars:
            root = self.voicings[self.chords[bar]][0]
            for beat, length, up in rhythm:
                n = int(length * self.beat)
                sig = supersaw(root + up + 12, n, (-6, 6)) * decay(n, 0.13) + 0.7 * supersaw(root + up, n, (0,)) * decay(n, 0.22)
                self.add(out, bar, beat, sig * env(n, 0.003, 0.03), 0.8)
                low_note = root if root > 30 else root + 12
                self.add(deep, bar, beat, np.sin(2 * np.pi * hz(low_note) * np.arange(n) / SR) * env(n, 0.006, 0.05), sub)
        return np.tanh(1.6 * filt(out, low=low)) * 0.7 + filt(deep, low=220)

    def guitars(self, bars, accents):
        """Two distorted takes, left and right: palm-muted eighths with open power chords on the accents."""
        out = self.track()
        for side in (0, 1):
            dry = np.zeros((2, self.n))
            for bar in bars:
                root = self.voicings[self.chords[bar]][0] + 12
                for s in sorted(set(range(0, 16, 2)) | set(accents)):
                    is_open = s in accents
                    n = int((0.6 if is_open else 0.24) * self.beat)
                    chord = (root, root + 7, root + 12) if is_open else (root, root + 7)
                    sig = sum(supersaw(x, n, (-4 + side, 5 - side)) for x in chord)
                    sig = sig * env(n, 0.002, 0.02, 0.35 if is_open else 0.05, 0.5 if is_open else 0.0)
                    i = int((bar * 4 + s / 4) * self.beat + (110 * side)) % self.n
                    m = min(n, self.n - i)
                    dry[side, i:i + m] += sig[:m] * (1.0 if is_open else 0.8)
            amp = np.tanh(5 * filt(dry[side], low=5000, high=140))
            out[side] = filt(amp, low=5500, high=110, order=3)
        return out

    def lead(self, parts, low, octave_bars=(), harmony_bars=()):
        """parts: (first bar, tune); a tune is a list of bars with (beat, length in beats, MIDI note)."""
        out = self.track()
        for start, tune in parts:
            for bar, notes in enumerate(tune, start):
                for beat, length, note in notes:
                    self.add(out, bar, beat, self._lead_note(note, length), 0.9)
                    if bar in octave_bars:
                        self.add(out, bar, beat, self._lead_note(note + 12, length), 0.36, -0.3)
                    if bar in harmony_bars and note % 12 in self.scale:
                        self.add(out, bar, beat, self._lead_note(self._third_below(note), length), 0.42, 0.4)
        out = filt(out, low=low, high=180)
        return out + 0.22 * np.roll(out[::-1], int(0.75 * self.beat), axis=1) + 0.1 * np.roll(out, int(1.5 * self.beat), axis=1)

    def _lead_note(self, note, length):
        n = int(length * 0.96 * self.beat) + int(0.06 * SR)
        t = np.arange(n) / SR
        pitch = 1 + 0.004 * np.sin(2 * np.pi * 5.3 * t) * np.clip((t - 0.25) / 0.3, 0, 1)
        pitch = pitch * 2 ** (-0.5 / 12 * np.exp(-t / 0.018))
        tone = supersaw(note, n, (-8, 0, 7), pitch) + 0.55 * supersaw(note - 12, n, (-4, 5), pitch)
        return tone * env(n, 0.012, 0.07, 0.5, 0.75)

    def _third_below(self, note):
        want = self.scale[(self.scale.index(note % 12) - 2) % 7]
        return next(x for x in range(note - 1, note - 6, -1) if x % 12 == want)

    def ensemble(self, notes, low, attack=0.12):
        """Sustained string section, wide. notes: (bar, beat, length, MIDI note, gain)."""
        out = self.track()
        for bar, beat, length, note, gain in notes:
            n = int(length * self.beat) + int(0.35 * SR)
            t = np.arange(n) / SR
            sides = []
            for _ in range(2):
                players = 0
                for cents in (-13, -5, 3, 10):
                    vib = 1 + 0.003 * np.sin(2 * np.pi * rng.uniform(4.6, 6.0) * t + rng.uniform(0, 6)) * np.clip(t / 0.4, 0, 1)
                    players = players + saw(hz(note) * 2 ** (cents / 1200) * vib, n, rng.random())
                sides.append(players / 4)
            self.add(out, bar, beat, np.stack(sides) * env(n, attack, 0.35), gain)
        return filt(out, low=low, high=150)

    def spiccato(self, bars, shape, low):
        """Short bowed eighths. shape = index into the chord per eighth."""
        out = self.track()
        n = int(0.24 * SR)
        for bar in bars:
            v = self.voicings[self.chords[bar]][1]
            for s, k in enumerate(shape):
                accent = 1.0 if s % 4 == 0 else 0.75
                for up, pan in ((0, -0.5), (12, 0.5)):
                    sig = np.stack([supersaw(v[k] + up, n, c) for c in ((-9, 1, 7), (-6, 3, 11))])
                    sig = sig * env(n, 0.012, 0.08, 0.09, 0.15) + 0.12 * rng.standard_normal((2, n)) * decay(n, 0.015)
                    self.add(out, bar, s / 2 + rng.uniform(0, 0.012), sig * np.array([[1 - pan * 0.5], [1 + pan * 0.5]]), 0.5 * accent)
        return filt(out, low=low, high=170)

    def brass(self, parts, power=1.0, gain=1.0):
        """Additive brass section: louder parts of a note are brighter. parts: (first bar, tune, transpose)."""
        out = self.track()
        for start, tune, up in parts:
            for bar, notes in enumerate(tune, start):
                for beat, length, note in notes:
                    n = int(length * 0.97 * self.beat) + int(0.09 * SR)
                    t = np.arange(n) / SR
                    level = env(n, 0.045, 0.1, 0.35, 0.72) * (1 + 0.12 * np.clip(t / 1.5, 0, 1))
                    f = hz(note + up)
                    for player, pan in enumerate((-0.45, 0.0, 0.45)):
                        drift = 1 + rng.uniform(-0.0025, 0.0025) + 0.0025 * np.sin(2 * np.pi * rng.uniform(4.8, 5.6) * t) * np.clip((t - 0.3) / 0.4, 0, 1)
                        scoop = 1 - 0.012 * np.exp(-t / 0.03)
                        phase = 2 * np.pi * np.cumsum(f * drift * scoop) / SR + rng.uniform(0, 6)
                        dull = 0.9 / (0.25 + 2.2 * power * level * (600 / (f + 300)))
                        sig = sum(np.sin(k * phase) * np.exp(-0.32 * dull * (k - 1)) / k ** 0.35 for k in range(1, min(22, int(9000 / f))))
                        self.add(out, bar, beat + rng.uniform(0, 0.02) * (player > 0), sig * level, 0.24 * gain, pan)
        return out

    def low_strings(self, bars, pulse, low):
        """Cellos and basses holding the root in octaves, leaning into every eighth; pulse = depth of that."""
        out = self.track()
        for bar in bars:
            root = self.voicings[self.chords[bar]][0]
            n = self.bar + int(0.06 * SR)
            t = np.arange(n) / SR
            lean = 1 - pulse + pulse * np.exp(-(np.arange(n) % (self.beat // 2)) / SR / 0.11)
            for note, gain in ((root + 12, 0.9), (root + 19, 0.6), (root + 24, 0.6)):
                sig = np.stack([supersaw(note, n, c) for c in ((-7, 0, 6), (-5, 2, 9))])
                sig = 0.7 * sig + 0.3 * sig[::-1]  # keep the low end near the middle
                self.add(out, bar, 0, sig * lean * env(n, 0.03, 0.07), gain)
            deep = root if root > 30 else root + 12
            self.add(out, bar, 0, np.sin(2 * np.pi * hz(deep) * t) * (0.5 + 0.5 * lean) * env(n, 0.02, 0.06), 0.2)
        return filt(out, low=low)

    def crash(self, out, bars, gain):
        n = int(2.5 * SR)
        hit = noise(2.5, high=4500) * decay(n, 0.7) * env(n, 0.002, 0.3)
        for bar in bars:
            self.add(out, bar, 0, np.stack([hit, np.roll(hit, 37)]), gain)

    def riser(self, out, end, bars, gain):
        n = bars * self.bar
        k = np.linspace(0, 1, n)
        x = rng.standard_normal((2, n))
        self.add(out, end - bars, 0, filt(x, low=1800, high=400) * (1 - k) * k ** 2 + filt(x, high=3500) * k ** 3, gain)

    def build(self, out, end, bars, snare):
        """Snare roll that doubles its speed towards the end."""
        for i in range(bars):
            div = 1 if i < bars / 2 else 2 if i < bars - 1 else 4
            for s in range(4 * div):
                p = (i + s / (4 * div)) / bars
                self.add(out, end - bars + i, s / div, snare, 0.12 + 0.45 * p * p)

    def master(self, mix, loud_bars, drive):
        mix = filt(mix, high=28)
        a, b = loud_bars
        mix = mix / np.sqrt((mix[:, a * self.bar:b * self.bar] ** 2).mean())
        return 0.85 * np.tanh(drive * mix)  # glue and peak control


# ------------------------------------------------------------------ drum sounds

def kick_sound(tau):
    n = int(0.4 * SR)
    t = np.arange(n) / SR
    out = np.sin(2 * np.pi * (47 * t + 6.5 * (1 - np.exp(-t / 0.028)))) * np.exp(-t / tau)
    out[:300] += 0.3 * noise(300 / SR, high=1500) * np.linspace(1, 0, 300)
    return out * env(n, 0.001, 0.05)


def snare_sound(tau):
    n = int(0.35 * SR)
    t = np.arange(n) / SR
    return 0.55 * noise(0.35, low=9000, high=900) * np.exp(-t / tau) + 0.7 * np.sin(2 * np.pi * (185 * t + 1.5 * (1 - np.exp(-t / 0.02)))) * np.exp(-t / 0.07)


def drum_sound(f, tau, skin):
    """Large ensemble drum: a few players, slightly apart."""
    n = int(0.7 * SR)
    t = np.arange(n) / SR
    out = np.zeros((2, n))
    for _ in range(4):
        tune = f * rng.uniform(0.96, 1.05)
        hit = np.sin(2 * np.pi * (tune * t + tune * 0.022 * (1 - np.exp(-t / 0.03)))) * np.exp(-t / tau)
        hit += 0.35 * np.sin(2 * np.pi * tune * 1.59 * t) * np.exp(-t / tau / 0.5)
        hit += skin * noise(0.7, low=2600, high=250) * np.exp(-t / 0.022)
        side = rng.uniform(0.6, 1.0)
        out += np.roll(hit * env(n, 0.001, 0.1), int(rng.uniform(0, 0.007) * SR)) * np.array([[side], [1.6 - side]]) * 0.3
    return out


def hat_sound(tau):
    return noise(0.25, high=7800) * decay(int(0.25 * SR), tau)


def bars(*spans):
    return [b for a, z in spans for b in range(a, z)]


# ------------------------------------------------------------------ the songs

def redline():
    """Bars: 0 riff, 8 theme, 24 lift, 32 break, 40 theme (full), 56 riff and bass."""
    theme = [
        [(0, .75, 74), (.75, .75, 70), (1.5, .5, 72), (2, 1.5, 74), (3.5, .5, 77)],
        [(0, 2.5, 74), (2.5, .5, 72), (3, 1, 70)],
        [(0, .75, 75), (.75, .75, 74), (1.5, .5, 70), (2, 2, 67)],
        [(0, 1.5, 69), (1.5, .5, 70), (2, 2, 72)],
        [(0, .75, 74), (.75, .75, 79), (1.5, .5, 77), (2, 1.5, 74), (3.5, .5, 72)],
        [(0, 2.5, 77), (2.5, .5, 74), (3, 1, 70)],
        [(0, 1, 72), (1, .5, 75), (1.5, 1.5, 79), (3, 1, 75)],
        [(0, 3, 78), (3, 1, 74)],
    ]
    answer = theme[:6] + [[(0, 1, 75), (1, .5, 74), (1.5, 1.5, 72), (3, 1, 70)], [(0, 2, 69), (2, 2, 66)]]
    lift = [
        [(0, 2, 79), (2, 1, 77), (3, 1, 75)],
        [(0, 2, 77), (2, 1, 81), (3, 1, 77)],
        [(0, 1.5, 82), (1.5, .5, 81), (2, 2, 79)],
        [(0, 3, 77), (3, 1, 74)],
        [(0, 2, 79), (2, 1, 82), (3, 1, 79)],
        [(0, 2, 81), (2, 1, 84), (3, 1, 81)],
        [(0, 4, 78)],
        [(0, 2, 81), (2, 2, 78)],
    ]
    a = "Gm Gm Eb F Gm Bb Cm D".split()
    riff = "Gm Gm Eb F".split()
    chords = riff * 2 + a * 2 + "Eb F Gm Bb Eb F D D".split() + "Gm Eb Bb F Gm Eb D D".split() + a * 2 + riff + "Gm Eb F D".split()
    song = Song(18568, chords, {
        "Gm": (31, (55, 62, 67, 70)), "Eb": (27, (55, 58, 63, 67)), "F": (29, (53, 60, 65, 69)),
        "Bb": (34, (53, 58, 65, 70)), "Cm": (36, (55, 60, 63, 67)), "D": (38, (54, 57, 62, 69)),
    }, scale=[7, 9, 10, 0, 2, 3, 5])
    full = bars((8, 32), (40, 56))

    kick, snare, hat, open_hat = kick_sound(0.10), snare_sound(0.10), hat_sound(0.022), hat_sound(0.10)
    kicks, perc = song.track(), song.track()
    hits = [(b, x) for b in full for x in ((0, 1.5, 2.5) if b % 2 else (0, 0.75, 2.5))]
    hits += [(b, x) for b in bars((4, 8), (36, 40)) for x in range(4)] + [(b, x) for b in bars((56, 64)) for x in (0, 2)]
    for bar, x in hits:
        song.add(kicks, bar, x, kick)
    for bar in full:
        for x in (1, 3):
            song.add(perc, bar, x, snare, 0.85)
        for s in range(8):
            song.add(perc, bar, s / 2, open_hat if s % 2 else hat, 0.3, 0.25)
        for s in range(16):
            song.add(perc, bar, s / 4, hat, (0.2, 0.09, 0.14, 0.09)[s % 4], -0.3)
        if bar % 4 == 3:
            for i, s in enumerate((12, 13, 14, 15)):
                song.add(perc, bar, s / 4, snare, 0.3 + 0.13 * i)
    for bar in bars((56, 62)):
        song.add(perc, bar, 2, snare, 0.6)
    song.crash(perc, (8, 16, 24, 32, 40, 48, 56), 0.45)
    song.build(perc, 8, 2, snare)
    song.build(perc, 40, 4, snare)
    song.riser(perc, 8, 4, 0.18)
    song.riser(perc, 40, 4, 0.22)

    duck = song.duck(hits, 0.06)
    pad = song.pads(900, 3800, song.ramp((0, .1), (8, .5), (24, .9), (32, .15), (40, .9), (56, .2), (64, .1)))
    pluck = song.plucks([0, 3, None, 1, 4, None, 2, 3, 0, 4, None, 1, 5, None, 3, 2], 4500, 0.06)
    pluck *= song.ramp((0, .5), (8, .35), (24, .5), (32, .45), (33, 1), (39.9, 1), (40, .45), (56, .5), (64, .5))
    bass = song.bass(bars((4, 32), (36, 64)), [(x / 2, 0.46, 12 if x == 7 else 0) for x in range(8)], 1300, 0.55)
    guitar = song.guitars(bars((0, 32), (40, 64)), (0, 3, 6, 10, 12))
    guitar *= song.ramp((0, .55), (7.9, .7), (8, 1), (31.9, 1), (32, .5), (40, 1), (55.9, 1), (56, .8), (63, .55), (64, .55))
    lead = song.lead([(8, theme), (16, answer), (24, lift), (40, theme), (48, answer)], 5500,
                     octave_bars=bars((40, 56)), harmony_bars=bars((24, 30), (48, 54)))
    send = 0.4 * pad + 0.5 * pluck + 0.12 * guitar + 0.4 * lead + 0.15 * perc
    return song.master(0.5 * pad * (1 - 0.4 * duck) + 0.42 * pluck + 0.5 * bass * (1 - 0.6 * duck) + 0.34 * guitar * (1 - 0.2 * duck)
                       + 0.72 * lead + 0.8 * kicks + 0.95 * perc + 0.28 * song.reverb(send, 1.9, 6500), (8, 32), 0.32)


def podium():
    """Bars: 0 strings, 8 drums and ostinato, 16 brass theme, 24 answer, 32 theme (fuller), 40 drums, 44 answer (full), 52 strings."""
    theme = [
        [(0, 1.5, 69), (1.5, .5, 71), (2, 1, 73), (3, 1, 76)],
        [(0, 2.5, 73), (2.5, .5, 71), (3, 1, 69)],
        [(0, 1.5, 73), (1.5, .5, 71), (2, 1, 69), (3, 1, 66)],
        [(0, 3, 69), (3, .5, 71), (3.5, .5, 73)],
        [(0, 1.5, 74), (1.5, .5, 73), (2, 1, 71), (3, 1, 66)],
        [(0, 2, 69), (2, 1, 74), (3, 1, 78)],
        [(0, 3, 76), (3, 1, 71)],
        [(0, 2, 71), (2, 2, 68)],
    ]
    answer = [
        [(0, 1, 78), (1, 1, 76), (2, 1.5, 74), (3.5, .5, 76)],
        [(0, 2, 76), (2, 1, 71), (3, 1, 74)],
        [(0, 1, 76), (1, 1, 73), (2, 2, 80)],
        [(0, 3, 78), (3, 1, 73)],
        [(0, 1, 74), (1, 1, 78), (2, 2, 81)],
        [(0, 2, 81), (2, 1, 76), (3, 1, 73)],
        [(0, 2, 78), (2, 1, 74), (3, 1, 71)],
        [(0, 4, 76)],
    ]
    a = "A A F#m D Bm D E E".split()
    b = "D E C#m F#m D A Bm E".split()
    chords = "F#m D A E F#m D Bm E".split() + "F#m F#m D D A A E E".split() + a + b + a + "F#m D Bm E".split() + b + "D A Bm E".split()
    song = Song(22050, chords, {
        "A": (33, (57, 61, 64, 69)), "F#m": (30, (57, 61, 66, 69)), "D": (26, (57, 62, 66, 69)),
        "Bm": (35, (59, 62, 66, 71)), "E": (28, (56, 59, 64, 68)), "C#m": (37, (56, 61, 64, 68)),
    }, scale=[9, 11, 1, 2, 4, 6, 8])
    drive, full = bars((8, 52)), bars((16, 40), (44, 52))

    boom, tom, tap = drum_sound(52, 0.24, 0.5), drum_sound(88, 0.16, 0.8), drum_sound(150, 0.09, 1.2)
    snare, hat = snare_sound(0.13), hat_sound(0.03)
    low, perc = song.track(), song.track()
    booms = [(bar, x) for bar in drive for x in ((0, 1, 2, 3) if bar in full else (0, 1.5, 3))]
    booms += [(bar, x) for bar in full if bar % 2 for x in (2.5, 3.5)]
    for bar, x in booms:
        song.add(low, bar, x, boom, 1.0 if x == 0 else 0.8)
    for bar in drive:
        for s, g in enumerate((1, .45, .6, .5, .9, .45, .65, .75)):
            song.add(low, bar, s / 2, tom, 0.55 * g)
        for s in range(16):
            if s % 4:
                song.add(perc, bar, s / 4, tap, 0.16 + 0.1 * (s % 2 == 0))
        for s in range(8):
            song.add(perc, bar, s / 2, hat, 0.16 if s % 2 else 0.24, 0.3)
        if bar in full:
            for x in (1, 3):
                song.add(perc, bar, x, snare, 0.5)
        if bar % 8 == 7:  # fill
            for s in range(8, 16):
                song.add(low, bar, s / 4, tom, 0.3 + 0.05 * (s - 8))
                song.add(perc, bar, s / 4, snare, 0.1 + 0.05 * (s - 8))
    song.crash(perc, (8, 16, 24, 32, 44, 52), 0.4)
    for end, length in ((8, 3), (16, 2), (24, 1), (32, 1), (44, 3)):
        song.riser(perc, end, length, 0.14)

    held = []
    for bar, name in enumerate(chords):
        gain = 0.5 if bar in full else 0.12 if 40 <= bar < 44 else 0.75
        held += [(bar, 0, 4, note + (12 if i > 1 else 0), gain) for i, note in enumerate(song.voicings[name][1])]
    strings = song.ensemble(held, 4200)
    line = [(start + i, beat, length, note + 12, 0.62) for start, tune in ((24, answer), (44, answer)) for i, notes in enumerate(tune) for beat, length, note in notes]
    counter = [(32 + i, x, 2, note, 0.5) for i, pair in enumerate(((81, 80), (81, 85), (81, 78), (78, 81), (78, 83), (81, 78), (80, 83), (80, 76))) for x, note in zip((0, 2), pair)]
    strings += song.ensemble(line + counter, 5500, attack=0.05)
    ostinato = song.spiccato(range(song.bars), (0, 2, 1, 2, 3, 2, 1, 2), 3800)
    ostinato *= song.ramp((0, 1), (40, 1.1), (44, .9), (52, 1), (56, 1))
    brass = song.brass([(16, theme, 0), (24, answer, -12), (32, theme, 0), (44, answer, 0)]) + song.brass([(32, theme, -12), (44, answer, -12)], 0.8, 0.8)
    basses = song.low_strings(bars((6, 54)), 0.5, 420) * song.ramp((0, 0), (6, 0), (8, 1), (51.9, 1), (54, .3), (56, 0))
    duck = song.duck(booms, 0.07)
    send = 0.6 * strings + 0.45 * ostinato + 0.6 * brass + 0.3 * perc + 0.12 * low
    return song.master(0.7 * strings + 0.55 * ostinato + 0.85 * brass + 1.7 * basses * (1 - 0.35 * duck) + 0.5 * low + 0.8 * perc
                       + 0.42 * song.reverb(send, 2.8, 5500), (16, 40), 0.33)


SONGS = {"redline": redline, "podium": podium}


def write(name, path):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    pcm = (SONGS[name]().T * 32767).round().astype("<i2").tobytes()
    codec = {".ogg": ["-c:a", "libvorbis", "-q:a", "5"], ".mp3": ["-b:a", "192k"]}.get(os.path.splitext(path)[1], [])
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "2", "-i", "-",
                    "-metadata", f"title=RacingGP: {name}", *codec, path], input=pcm, check=True)
    print("wrote", path)


def main():
    if len(sys.argv) == 3:
        write(sys.argv[1], sys.argv[2])
    else:
        for name in SONGS:
            write(name, os.path.join(OUT, f"menu_{name}.ogg"))


if __name__ == "__main__":
    main()
