#!/usr/bin/env python3
"""Synthesise the power unit sounds in assets/audio/engine/ (needs numpy).

Everything is generated from scratch: no recordings or third-party samples.

    python3 tools/make_engine_sounds.py

Engine loops (engine_on_<rpm>.wav / engine_off_<rpm>.wav)
  A 90-degree V6 fires six times per cycle (two crank revolutions). Each loop is that pulse
  train, filtered by the exhaust and bodywork as they would sound at <rpm>, on / off throttle.
  All loops hold the same number of engine cycles in the same number of samples and share one set
  of phases, so the game can run them in lockstep at a single pitch (rpm / NOMINAL_RPM) and
  crossfade between them without beating or cancellation.
  NOMINAL_RPM, ANCHORS and the file names must match scripts/vehicle/engine_audio.gd.
"""
import os
import struct

import numpy as np

SR = 48000
NOMINAL_RPM = 8000.0
ANCHORS = [4000, 6000, 8500, 11000, 13000, 15000]
CYCLES = 160
SAMPLES_PER_CYCLE = 720  # 48000 Hz / (8000 rpm / 120)
N = CYCLES * SAMPLES_PER_CYCLE
OVERSAMPLE = 4
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio", "engine")


def write_wav(name, x, loop=False):
    data = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
    chunks = b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, SR, SR * 2, 2, 16)
    chunks += b"data" + struct.pack("<I", len(data)) + data
    if loop:  # "smpl" chunk: Godot's importer turns this into a forward loop
        smpl = struct.pack("<9I", 0, 0, 1000000000 // SR, 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<6I", 0, 0, 0, len(x) - 1, 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    with open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


def bell(f, centre, octaves, gain_db):
    """Peaking gain (linear) around a centre frequency."""
    d = np.log2(np.maximum(f, 1.0) / centre) / octaves
    return 10.0 ** (gain_db / 20.0 * np.exp(-0.5 * d * d))


def lowpass(f, cutoff, order):
    return 1.0 / np.sqrt(1.0 + (f / cutoff) ** (2 * order))


def highpass(f, cutoff, order):
    r = np.maximum(f, 1e-3) / cutoff
    return r ** order / np.sqrt(1.0 + r ** (2 * order))


def engine_layer(rpm, on):
    """Complex spectrum (rfft of N samples) of one loop."""
    rng = np.random.default_rng(2026)  # the same firing events in every layer
    n = N * OVERSAMPLE
    # Stored time runs at NOMINAL_RPM; stretch converts stored Hz into real Hz at this rpm
    stretch = rpm / NOMINAL_RPM
    f = np.fft.rfftfreq(n, 1.0 / (SR * OVERSAMPLE)) * stretch

    # Firing events. Small fixed differences between cylinders and banks add the half orders
    # that make a V6 growl instead of buzz; random cycle-to-cycle variation adds roughness.
    cyl_amp = np.array([1.12, 0.74, 1.18, 0.70, 1.08, 0.80])
    cyl_time = np.array([0.0, 0.017, -0.003, 0.020, 0.002, 0.014])
    cyc = np.arange(CYCLES)[:, None]
    jitter = 0.0012 if on else 0.003
    spread = 0.07 if on else 0.22
    t = (cyc + np.arange(6) / 6.0 + cyl_time + rng.normal(0, 1, (CYCLES, 6)) * jitter) / CYCLES
    a = cyl_amp * np.maximum(0.1, 1.0 + rng.normal(0, 1, (CYCLES, 6)) * spread)
    pos = (t.ravel() % 1.0) * n
    i0 = np.floor(pos).astype(int)
    frac = pos - i0
    train = np.zeros(n)
    np.add.at(train, i0 % n, a.ravel() * (1 - frac))
    np.add.at(train, (i0 + 1) % n, a.ravel() * frac)
    T = np.fft.rfft(train)

    # Exhaust blowdown pulse: fast rise, slower decay (seconds, independent of rpm)
    rise, decay = (0.00004, 0.00030) if on else (0.00016, 0.00075)
    w = 2j * np.pi * f
    pulse = 1.0 / ((1 + w * rise) * (1 + w * decay))
    pulse *= (np.maximum(f, 20.0) / 1000.0) ** 0.6  # a pipe end radiates high frequencies better
    x = np.fft.irfft(T * pulse, n)
    x -= x.mean()
    x /= np.sqrt(np.mean(x * x))

    # Combustion / jet noise that swells with every pulse
    env = np.maximum(np.fft.irfft(T / (1 + w * 0.0007), n), 0.0)
    env /= env.mean()
    noise = rng.normal(0, 1, n)
    x += noise * env * (0.42 if on else 0.30) * (0.7 + 0.5 * rpm / 15000.0)

    # Steep pressure fronts under load
    drive = 1.5 if on else 0.7
    x = np.tanh(drive * (x + 0.25))
    X = np.fft.rfft(x)[: N // 2 + 1] / OVERSAMPLE
    f = f[: N // 2 + 1]

    # Fixed resonances of tailpipe, airbox and bodywork, in real Hz
    if on:
        eq = bell(f, 300, 0.6, 9) * bell(f, 900, 0.5, 2) * bell(f, 1750, 0.45, 7)
        eq *= bell(f, 3100, 0.35, 6) * lowpass(f, 5200, 2)
    else:
        eq = bell(f, 260, 0.6, 5) * bell(f, 620, 0.45, 5) * bell(f, 1400, 0.4, 3)
        eq *= lowpass(f, 2300, 2)
    X *= eq * highpass(f, 110, 2)
    X *= lowpass(np.fft.rfftfreq(N, 1.0 / SR), 12000, 8)  # headroom for the highest pitch (x1.9)
    X[0] = 0
    return X


def make_engine():
    layers = {(r, on): engine_layer(r, on) for r in ANCHORS for on in (True, False)}
    phase = np.exp(1j * np.angle(layers[(11000, True)]))
    out = {}
    for (rpm, on), X in layers.items():
        x = np.fft.irfft(np.abs(X) * phase, N)
        x /= np.sqrt(np.mean(x * x))
        level_db = np.interp(rpm, ANCHORS, [-9, -6.5, -4, -1.5, -0.5, 0]) + (0 if on else -8)
        out[(rpm, on)] = x * 10 ** (level_db / 20)
    peak = max(np.abs(x).max() for x in out.values())
    for (rpm, on), x in out.items():
        write_wav("engine_%s_%d" % ("on" if on else "off", rpm), x / peak * 0.95, loop=True)


def circular_noise(rng, n, lo, hi):
    f = np.fft.rfftfreq(n, 1.0 / SR)
    x = np.fft.irfft(np.fft.rfft(rng.normal(0, 1, n)) * highpass(f, lo, 3) * lowpass(f, hi, 3), n)
    return x / np.sqrt(np.mean(x * x))


def make_whines():
    """Turbo whistle and MGU-K gear whine. Integer cycles per loop keep them seamless."""
    rng = np.random.default_rng(7)
    n = 2 * SR
    t = np.arange(n) / SR
    wob = 0.6 * np.sin(2 * np.pi * 3 * t) + 0.4 * np.sin(2 * np.pi * 7 * t + 1)
    turbo = np.sin(2 * np.pi * 5200 * t + wob) + 0.35 * np.sin(2 * np.pi * 7350 * t + 1.4 * wob)
    turbo += 0.55 * circular_noise(rng, n, 3500, 8000)
    write_wav("turbo", turbo / np.abs(turbo).max() * 0.8, loop=True)

    ers = np.zeros(n)
    for hz, amp in ((1900, 1.0), (1900 * 2, 0.45), (2850, 0.35), (5700, 0.15)):
        ers += amp * np.sin(2 * np.pi * hz * t + 0.5 * wob * hz / 1900 + hz)
    ers *= 1 + 0.15 * np.sin(2 * np.pi * 31 * t)
    write_wav("ers", ers / np.abs(ers).max() * 0.8, loop=True)


def burst(rng, dur, attack, decay, lo, hi):
    n = int(dur * SR)
    t = np.arange(n) / SR
    env = np.minimum(t / attack, 1.0) * np.exp(-t / decay)
    return circular_noise(rng, n, lo, hi) * env


def finish(x, peak):
    fade = int(0.004 * SR)
    x = x.copy()
    x[-fade:] *= np.linspace(1, 0, fade)
    return np.tanh(x / np.abs(x).max() * 1.8) / np.tanh(1.8) * peak


def make_shots():
    rng = np.random.default_rng(11)
    # Upshift: the ignition cut ends with unburnt fuel lighting in the exhaust, a short hard crack
    for i in range(2):
        dur = 0.22
        t = np.arange(int(dur * SR)) / SR
        x = 1.1 * burst(rng, dur, 0.0004, 0.016, 500, 5500)
        x += 0.5 * burst(rng, dur, 0.002, 0.05, 150, 1400)
        x += 1.6 * np.sin(2 * np.pi * (95 * t + 1.6 * (1 - np.exp(-t / 0.012)))) * np.exp(-t / 0.035)
        write_wav("shift_up_%d" % (i + 1), finish(x, 0.9), loop=False)
    # Downshift: softer double pop under the throttle blip
    for i in range(2):
        dur = 0.26
        x = 0.9 * burst(rng, dur, 0.0008, 0.018, 250, 2600)
        d = int((0.045 + 0.012 * i) * SR)
        x[d:] += 0.7 * burst(rng, dur, 0.0008, 0.022, 200, 2200)[: len(x) - d]
        write_wav("shift_down_%d" % (i + 1), finish(x, 0.8))
    # Overrun crackle
    for i in range(3):
        x = burst(rng, 0.12, 0.0005, 0.007 + 0.004 * i, 300, 3200 + 600 * i)
        x += 0.5 * burst(rng, 0.12, 0.001, 0.02, 120, 700)
        write_wav("pop_%d" % (i + 1), finish(x, 0.8))
    # Turbo bypass on lift-off: a falling hiss with a light flutter
    dur = 0.55
    t = np.arange(int(dur * SR)) / SR
    x = burst(rng, dur, 0.012, 0.13, 1800, 7000)
    x *= 1 + 0.55 * np.sin(2 * np.pi * (34 * t - 12 * t * t))
    write_wav("bypass", finish(x, 0.6))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    make_engine()
    make_whines()
    make_shots()
    print("wrote", len([f for f in os.listdir(OUT) if f.endswith(".wav")]), "files to", os.path.normpath(OUT))
