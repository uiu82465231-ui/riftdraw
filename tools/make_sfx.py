"""Synthesise RIFTDRAW's short UI / battle sounds into assets/sfx/*.wav.

Pure Python (no samples, no third-party packages): every sound is made from sine / saw /
noise oscillators with simple envelopes and one-pole filters, so the files are original and
free to use. Deterministic (fixed random seed). Re-run after editing:

    python tools/make_sfx.py
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")
rng = random.Random(20261130)


def env(n, attack, decay_pow=2.0):
    a = max(1, int(attack * RATE))
    out = []
    for i in range(n):
        if i < a:
            out.append(i / a)
        else:
            out.append((1.0 - (i - a) / max(1, n - a)) ** decay_pow)
    return out


def sine(freq, dur, phase=0.0, vib=0.0, vib_rate=5.0):
    n = int(dur * RATE)
    out, ph = [], phase
    for i in range(n):
        f = freq(i / RATE) if callable(freq) else freq
        f *= 1.0 + vib * math.sin(2 * math.pi * vib_rate * i / RATE)
        ph += 2 * math.pi * f / RATE
        out.append(math.sin(ph))
    return out


def saw(freq, dur):
    n = int(dur * RATE)
    out, ph = [], 0.0
    for i in range(n):
        f = freq(i / RATE) if callable(freq) else freq
        ph = (ph + f / RATE) % 1.0
        out.append(2.0 * ph - 1.0)
    return out


def noise(dur):
    return [rng.uniform(-1, 1) for _ in range(int(dur * RATE))]


def lowpass(x, cutoff):
    a = 1.0 - math.exp(-2 * math.pi * cutoff / RATE)
    y, s = [], 0.0
    for v in x:
        s += a * (v - s)
        y.append(s)
    return y


def highpass(x, cutoff):
    lp = lowpass(x, cutoff)
    return [a - b for a, b in zip(x, lp)]


def mul(x, e):
    return [a * b for a, b in zip(x, e)]


def mix(*parts):
    n = max(len(p[1]) + int(p[0] * RATE) for p in parts)
    out = [0.0] * n
    for off, sig, gain in parts:
        o = int(off * RATE)
        for i, v in enumerate(sig):
            out[o + i] += v * gain
    return out


def write(name, x, peak=0.85):
    m = max(1e-6, max(abs(v) for v in x))
    x = [v / m * peak for v in x]
    fade = int(0.004 * RATE)
    for i in range(min(fade, len(x))):
        x[-1 - i] *= i / fade
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in x))
    print("wrote", os.path.normpath(path), "%.2fs" % (len(x) / RATE))


def main():
    os.makedirs(OUT, exist_ok=True)
    d = 0.05
    write("ui_click", mix((0, mul(sine(1300, d), env(int(d * RATE), 0.002, 4)), 1.0),
                          (0, mul(highpass(noise(d), 3000), env(int(d * RATE), 0.001, 6)), 0.3)), 0.6)
    d = 0.22   # card leaves the hand: airy swish
    sw = lowpass(noise(d), 2500)
    write("card_play", mix((0, mul(highpass(sw, 400), env(int(d * RATE), 0.06, 1.5)), 1.0),
                           (0.02, mul(sine(lambda t: 500 + 900 * t / 0.2, 0.18), env(int(0.18 * RATE), 0.01, 3)), 0.25)), 0.7)
    d = 0.2    # face-down card set on wood
    write("trap_set", mix((0, mul(sine(lambda t: 140 - 60 * t / d, d), env(int(d * RATE), 0.003, 3)), 1.0),
                          (0, mul(lowpass(noise(0.06), 1800), env(int(0.06 * RATE), 0.001, 4)), 0.6)), 0.75)
    d = 0.5    # trap springs: snap + rising sting
    snap = mul(highpass(noise(0.05), 1500), env(int(0.05 * RATE), 0.001, 5))
    sting = mul(saw(lambda t: 330 * (2 ** (int(t / 0.08) * 4 / 12.0)), 0.42), env(int(0.42 * RATE), 0.01, 1.6))
    write("trap_trigger", mix((0, snap, 1.0), (0.03, lowpass(sting, 2600), 0.55)))
    d = 0.55   # Breaker: glassy shatter, clearly different from the trap sting
    cr = []
    for k in range(9):
        t0 = rng.uniform(0, 0.25)
        b = mul(highpass(noise(0.08), 3500), env(int(0.08 * RATE), 0.001, 4))
        cr.append((t0, b, rng.uniform(0.4, 1.0)))
    ping = mul(mix((0, sine(2600, d), 0.5), (0, sine(3710, d), 0.35)), env(int(d * RATE), 0.002, 3))
    write("breaker", mix((0, mul(sine(lambda t: 90 - 40 * t, 0.25), env(int(0.25 * RATE), 0.002, 3)), 0.8), (0, ping, 0.4), *cr))
    d = 0.7    # Brace: metallic ward ring
    ring = mix((0, sine(523, d), 0.6), (0, sine(1311, d), 0.35), (0, sine(2049, d), 0.2), (0, sine(784, d), 0.3))
    write("brace", mul(ring, env(int(d * RATE), 0.004, 2.5)))
    d = 0.8    # Chain opens: low gong + time-slow swoop
    gong = mul(mix((0, sine(98, d), 0.8), (0, sine(147, d), 0.45), (0, sine(262, d), 0.2)), env(int(d * RATE), 0.01, 1.8))
    swoop = mul(sine(lambda t: 900 - 700 * t / 0.6, 0.6), env(int(0.6 * RATE), 0.05, 2))
    write("chain_open", mix((0, gong, 1.0), (0, swoop, 0.25)))
    d = 0.25
    write("chain_link", mul(mix((0, sine(880, d), 0.6), (0.06, sine(1320, d - 0.06), 0.5)), env(int(d * RATE), 0.003, 2.5)), 0.6)
    d = 0.2
    write("chain_resolve", mul(mix((0, sine(660, d), 0.7), (0, sine(990, d), 0.25)), env(int(d * RATE), 0.002, 3)), 0.6)
    d = 1.3    # tower breaks: rumble + crumble
    rumble = mul(lowpass(noise(d), 180), env(int(d * RATE), 0.01, 1.4))
    crumbs = [(rng.uniform(0.05, 0.9), mul(lowpass(noise(0.07), 1200), env(int(0.07 * RATE), 0.001, 3)), rng.uniform(0.3, 0.8)) for _ in range(14)]
    boom = mul(sine(lambda t: 70 - 30 * t, 0.5), env(int(0.5 * RATE), 0.002, 2))
    write("tower_break", mix((0, rumble, 1.0), (0, boom, 0.9), *crumbs))
    d = 0.95   # Inner Base exposed: two-tone horn
    horn = mix((0, saw(196, 0.45), 1.0), (0.45, saw(262, 0.5), 1.0))
    write("base_open", mul(lowpass(horn, 1400), env(len(horn), 0.04, 1.2)), 0.7)
    notes = [523, 659, 784, 1047]
    write("victory", mix(*[(i * 0.14, mul(mix((0, sine(f, 0.55), 0.7), (0, sine(f * 2, 0.55), 0.15)), env(int(0.55 * RATE), 0.005, 2)), 1.0) for i, f in enumerate(notes)]), 0.7)
    notes = [392, 349, 311, 262]
    write("defeat", mix(*[(i * 0.2, mul(lowpass(saw(f, 0.6), 1200), env(int(0.6 * RATE), 0.01, 1.8)), 1.0) for i, f in enumerate(notes)]), 0.6)
    d = 0.12
    write("hit", mix((0, mul(lowpass(noise(d), 900), env(int(d * RATE), 0.001, 3)), 1.0),
                     (0, mul(sine(110, d), env(int(d * RATE), 0.001, 3)), 0.6)), 0.6)


if __name__ == "__main__":
    main()
