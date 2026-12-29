#!/usr/bin/env python3
"""Synthesise the power unit sounds in assets/audio/engine/ (needs numpy).

Everything is generated from scratch: no recordings or third-party samples.

    python3 tools/make_engine_sounds.py [car=profile ...]

With no arguments every car gets its own profile. "tr5=v10" gives one car another one; then set
"revs" in that car's resources/cars/<car>_voice.tres to the value it prints.

Engine loops (<car>/engine_on_<rpm>.wav / engine_off_<rpm>.wav)
  Every cylinder fires once per cycle (two crank revolutions). Each loop is that pulse train,
  filtered by the exhaust and bodywork as they would sound at <rpm>, on / off throttle.
  All loops hold the same number of engine cycles in the same number of samples and share one set
  of phases, so the game can run them in lockstep at a single pitch (rpm * revs / NOMINAL_RPM)
  and crossfade between them without beating or cancellation.
  NOMINAL_RPM, ANCHORS and the file names must match scripts/vehicle/engine_audio.gd.
"""
import os
import struct
import sys

import numpy as np

SR = 48000
NOMINAL_RPM = 8000.0
ANCHORS = [4000, 6000, 8500, 11000, 13000, 15000]
CYCLES = 160
SAMPLES_PER_CYCLE = 720  # 48000 Hz / (8000 rpm / 120)
N = CYCLES * SAMPLES_PER_CYCLE
OVERSAMPLE = 4

# amp / time: per-cylinder strength and timing error (in cycles), in firing order
# revs: engine rpm heard at 1 rpm in the game (a V10 screams to ~18000 while the car's gearing
#       keeps the 15000 rpm redline)
# eq_on / eq_off: (centre Hz, width in octaves, gain dB); cutoff: high-frequency roll-off on / off
# The five cars. Neil picked these from samples. Known differences between the real 2026 power units
# are few (small Ferrari turbo, large Mercedes and Audi turbos, McLaren runs the Mercedes unit);
# the timbres are our interpretation. Turbo and gearshift character: resources/cars/*_voice.tres.
MERCEDES_FIRING = dict(
    revs=0.8, drive=1.7, noise=0.36,
    amp=[1.12, 0.80, 1.10, 0.78, 1.08, 0.82], time=[0.0, 0.014, -0.002, 0.016, 0.002, 0.012])
PROFILES = {
    # Red Bull: the lowest and roughest, strong growl
    "gp1": dict(
        revs=0.8, decay=0.00060, drive=2.9, noise=0.66,
        amp=[1.40, 0.45, 1.30, 0.42, 1.25, 0.52], time=[0.0, 0.040, -0.006, 0.044, 0.004, 0.034],
        eq_on=[(170, 0.6, 13), (420, 0.45, 8), (1000, 0.45, 3), (2300, 0.4, 3)],
        eq_off=[(170, 0.7, 9), (420, 0.5, 7), (900, 0.4, 3)], cutoff=(3000, 1700)),
    # Ferrari: the brightest
    "df2": dict(
        revs=0.8, decay=0.00030, drive=1.9, noise=0.40,
        amp=[1.16, 0.74, 1.14, 0.72, 1.12, 0.78], time=[0.0, 0.017, -0.003, 0.019, 0.002, 0.015],
        eq_on=[(330, 0.6, 9), (820, 0.45, 8), (1900, 0.45, 9), (3600, 0.35, 5)],
        eq_off=[(300, 0.6, 6), (760, 0.45, 6), (1700, 0.4, 3)], cutoff=(5400, 2400)),
    # Mercedes: smooth and full
    "ld3": dict(
        MERCEDES_FIRING, decay=0.00045,
        eq_on=[(240, 0.8, 11), (600, 0.5, 5), (1450, 0.5, 4), (2700, 0.4, 1)],
        eq_off=[(220, 0.7, 8), (520, 0.5, 4)], cutoff=(3500, 1700)),
    # Audi: raspy, metallic
    "pu4": dict(
        revs=0.8, decay=0.00034, drive=2.6, noise=0.62,
        amp=[1.30, 0.62, 0.98, 0.84, 1.18, 0.66], time=[0.0, 0.030, 0.012, 0.010, -0.008, 0.028],
        eq_on=[(260, 0.5, 7), (640, 0.35, 11), (1250, 0.35, 9), (2900, 0.4, 6)],
        eq_off=[(240, 0.6, 6), (620, 0.4, 8), (1250, 0.4, 4)], cutoff=(4400, 2200)),
    # McLaren: the Mercedes engine through a slightly brighter exhaust
    "tr5": dict(
        MERCEDES_FIRING, decay=0.00040,
        eq_on=[(270, 0.8, 10), (700, 0.5, 6), (1650, 0.5, 6), (3000, 0.4, 3)],
        eq_off=[(240, 0.7, 8), (600, 0.5, 5)], cutoff=(4000, 1900)),
    # Not used by any car: the earlier shared sound (v6_deep) and other eras
    "v6": dict(
        revs=1.0, decay=0.00030, drive=1.5, noise=0.42,
        amp=[1.12, 0.74, 1.18, 0.70, 1.08, 0.80], time=[0.0, 0.017, -0.003, 0.020, 0.002, 0.014],
        eq_on=[(300, 0.6, 9), (900, 0.5, 2), (1750, 0.45, 7), (3100, 0.35, 6)],
        eq_off=[(260, 0.6, 5), (620, 0.45, 5), (1400, 0.4, 3)], cutoff=(5200, 2300)),
    # Same engine, heard from the exhaust side: more low end and growl, less edge
    "v6_deep": dict(
        revs=0.8, decay=0.00050, drive=2.0, noise=0.50,
        amp=[1.25, 0.60, 1.20, 0.55, 1.15, 0.65], time=[0.0, 0.026, -0.004, 0.030, 0.003, 0.022],
        eq_on=[(220, 0.7, 12), (520, 0.5, 6), (1300, 0.5, 4), (2600, 0.4, 2)],
        eq_off=[(200, 0.7, 8), (480, 0.5, 5)], cutoff=(3300, 1700)),
    # 2.4 l flat-plane V8, 18000 rpm era: hard, raw, strong half-bank component
    "v8": dict(
        revs=1.2, decay=0.00022, drive=2.2, noise=0.38,
        amp=[1.24, 0.64, 1.16, 0.70, 1.22, 0.62, 1.18, 0.68], time=[0.0, 0.021, 0.001, 0.024, -0.002, 0.022, 0.003, 0.019],
        eq_on=[(480, 0.7, 13), (1200, 0.5, 4), (2400, 0.45, 7), (4300, 0.4, 5)],
        eq_off=[(420, 0.6, 5), (1000, 0.5, 5), (2100, 0.4, 3)], cutoff=(7500, 3400)),
    # 3.0 l V10, 19000 rpm era: the high scream. The odd bank spacing gives order 2.5
    "v10": dict(
        revs=1.25, decay=0.00018, drive=1.9, noise=0.28,
        amp=[1.22, 0.70, 1.18, 0.74, 1.24, 0.68, 1.16, 0.76, 1.20, 0.72],
        time=[0.0, 0.018, 0.0, 0.020, -0.002, 0.018, 0.002, 0.016, 0.0, 0.020],
        eq_on=[(650, 0.6, 13), (1500, 0.5, 4), (3000, 0.45, 8), (5200, 0.4, 5)],
        eq_off=[(560, 0.6, 5), (1300, 0.5, 5), (2700, 0.4, 3)], cutoff=(8500, 4000)),
    # 3.5 l V12, early 1990s: smooth and singing, the most even of them all
    "v12": dict(
        revs=1.0, decay=0.00020, drive=1.3, noise=0.20,
        amp=[1.14, 0.82, 1.11, 0.85, 1.15, 0.81, 1.12, 0.86, 1.11, 0.83, 1.14, 0.84],
        time=[0.0, 0.011, 0.0, 0.013, 0.0, 0.011, 0.002, 0.010, 0.0, 0.012, 0.0, 0.011],
        eq_on=[(640, 0.6, 12), (1350, 0.5, 4), (2700, 0.5, 8), (4800, 0.4, 3)],
        eq_off=[(500, 0.7, 6), (1100, 0.5, 5), (2300, 0.4, 3)], cutoff=(7500, 3600)),
}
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


def engine_layer(rpm, on, prof):
    """Complex spectrum (rfft of N samples) of one loop."""
    rng = np.random.default_rng(2026)  # the same firing events in every layer
    n = N * OVERSAMPLE
    # Stored time runs at NOMINAL_RPM; stretch converts stored Hz into real Hz at this rpm
    stretch = rpm * prof["revs"] / NOMINAL_RPM
    f = np.fft.rfftfreq(n, 1.0 / (SR * OVERSAMPLE)) * stretch

    # Firing events. Small fixed differences between cylinders and banks add the half orders
    # that make a V6 growl instead of buzz; random cycle-to-cycle variation adds roughness.
    cyl_amp = np.array(prof["amp"])
    cyl_time = np.array(prof["time"])
    cylinders = len(cyl_amp)
    cyc = np.arange(CYCLES)[:, None]
    jitter = 0.0012 if on else 0.003
    spread = 0.07 if on else 0.22
    t = (cyc + np.arange(cylinders) / cylinders + cyl_time + rng.normal(0, 1, (CYCLES, cylinders)) * jitter) / CYCLES
    a = cyl_amp * np.maximum(0.1, 1.0 + rng.normal(0, 1, (CYCLES, cylinders)) * spread)
    pos = (t.ravel() % 1.0) * n
    i0 = np.floor(pos).astype(int)
    frac = pos - i0
    train = np.zeros(n)
    np.add.at(train, i0 % n, a.ravel() * (1 - frac))
    np.add.at(train, (i0 + 1) % n, a.ravel() * frac)
    T = np.fft.rfft(train)

    # Exhaust blowdown pulse: fast rise, slower decay (seconds, independent of rpm)
    rise, decay = (0.00004, prof["decay"]) if on else (0.00016, 0.00075)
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
    x += noise * env * prof["noise"] * (1.0 if on else 0.7) * (0.7 + 0.5 * rpm / 15000.0)

    # Steep pressure fronts under load
    drive = prof["drive"] * (1.0 if on else 0.45)
    x = np.tanh(drive * (x + 0.25))
    X = np.fft.rfft(x)[: N // 2 + 1] / OVERSAMPLE
    f = f[: N // 2 + 1]

    # Fixed resonances of tailpipe, airbox and bodywork, in real Hz
    eq = lowpass(f, prof["cutoff"][0 if on else 1], 2)
    for band in prof["eq_on" if on else "eq_off"]:
        eq = eq * bell(f, *band)
    X *= eq * highpass(f, 110, 2)
    X *= lowpass(np.fft.rfftfreq(N, 1.0 / SR), 12000 / prof["revs"], 8)  # headroom for the highest pitch
    X[0] = 0
    return X


CARS = ["gp1", "df2", "ld3", "pu4", "tr5"]
LOOP_RMS = 0.335  # of the 11000 rpm on-throttle loop: every car is equally loud


def engine_loops(profile):
    prof = PROFILES[profile]
    layers = {(r, on): engine_layer(r, on, prof) for r in ANCHORS for on in (True, False)}
    phase = np.exp(1j * np.angle(layers[(11000, True)]))
    out = {}
    for (rpm, on), X in layers.items():
        x = np.fft.irfft(np.abs(X) * phase, N)
        x /= np.sqrt(np.mean(x * x))
        level_db = np.interp(rpm, ANCHORS, [-9, -6.5, -4, -1.5, -0.5, 0]) + (0 if on else -8)
        out[(rpm, on)] = x * 10 ** (level_db / 20)
    peak = max(np.abs(x).max() for x in out.values())
    gain = min(LOOP_RMS / np.sqrt(np.mean(out[(11000, True)] ** 2)), 0.95 / peak)
    return {k: x * gain for k, x in out.items()}


def make_engine(car, profile):
    os.makedirs(os.path.join(OUT, car), exist_ok=True)
    for (rpm, on), x in engine_loops(profile).items():
        write_wav("%s/engine_%s_%d" % (car, "on" if on else "off", rpm), x, loop=True)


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
    chosen = {car: car for car in CARS}
    if len(sys.argv) > 1:
        chosen = dict(arg.split("=") for arg in sys.argv[1:])
    os.makedirs(OUT, exist_ok=True)
    for car, profile in chosen.items():
        make_engine(car, profile)
        print("%s: %s, revs = %.2f" % (car, profile, PROFILES[profile]["revs"]))
    make_whines()
    make_shots()
    print("wrote to", os.path.normpath(OUT))
