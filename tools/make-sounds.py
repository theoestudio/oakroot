#!/usr/bin/env python3
"""Generate warm storybook one-shot SFX WAVs for Oakroot under audio/."""
from __future__ import annotations

import math
import os
import random
import struct
import wave

RATE = 22050
OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "audio"))


def _write_wav(name: str, samples: list[float]) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, f"{name}.wav")
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 28000.0 / max(peak, 1e-6)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(RATE)
        frames = bytearray()
        for s in samples:
            v = max(-32767, min(32767, int(round(s * scale))))
            frames.extend(struct.pack("<h", v))
        wf.writeframes(bytes(frames))
    print(f"wrote {name}.wav ({len(samples) / RATE:.2f}s)")


def _env(t: float, attack: float, dur: float, decay: float = 5.5) -> float:
    if t < 0.0 or t > dur:
        return 0.0
    a = min(1.0, t / max(attack, 1e-4))
    tail = math.exp(-decay * max(0.0, t - attack) / max(dur, 1e-4))
    edge = min(1.0, (dur - t) / 0.012)
    return a * tail * edge


def _marimba(t: float, freq: float) -> float:
    return 0.72 * math.sin(2.0 * math.pi * freq * t) + 0.22 * math.sin(2.0 * math.pi * freq * 2.0 * t) * math.exp(-12.0 * t)


def make_all() -> None:
    rng = random.Random(3301)

    # swap: light woody slide tick (0.09s)
    dur = 0.09
    _write_wav("swap", [
        _env(t, 0.004, dur, 7.0) * _marimba(t, 360.0 + 240.0 * (t / dur))
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # invalid: low dull double thud (0.15s)
    dur = 0.15
    _write_wav("invalid", [
        (_env(t, 0.005, 0.06, 6.0) * math.sin(2.0 * math.pi * 175.0 * t) +
         _env(t - 0.065, 0.005, 0.08, 6.0) * math.sin(2.0 * math.pi * 140.0 * max(0.0, t - 0.065)))
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # match: cheerful wooden marimba pop chord (0.22s)
    dur = 0.22
    _write_wav("match", [
        (_env(t, 0.005, dur, 4.5) * _marimba(t, 523.25) * 0.65 +
         _env(t - 0.035, 0.005, dur - 0.035, 4.5) * _marimba(t - 0.035, 659.25) * 0.65 +
         _env(t - 0.07, 0.005, dur - 0.07, 4.5) * _marimba(t - 0.07, 783.99) * 0.7)
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # cascade: bright ascending sparkle (0.28s)
    dur = 0.28
    notes = [(0.0, 659.25), (0.055, 783.99), (0.11, 987.77), (0.165, 1174.66)]
    _write_wav("cascade", [
        sum(_env(t - st, 0.004, dur - st, 5.0) * _marimba(t - st, f) for st, f in notes)
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # bomb: warm deep thump + fizzle pop (0.34s)
    dur = 0.34
    _write_wav("bomb", [
        _env(t, 0.004, dur, 6.5) * (
            0.75 * math.sin(2.0 * math.pi * (190.0 * math.exp(-7.0 * t) + 52.0) * t) +
            0.25 * (rng.random() * 2.0 - 1.0) * math.exp(-10.0 * t)
        )
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # line: breezy harmonic sweep (0.24s)
    dur = 0.24
    _write_wav("line", [
        _env(t, 0.006, dur, 4.8) * (
            0.55 * _marimba(t, 440.0 + 620.0 * (t / dur)) +
            0.20 * (rng.random() * 2.0 - 1.0) * math.sin(math.pi * t / dur)
        )
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # jar_break: glass chime + berry thump (0.22s)
    dur = 0.22
    _write_wav("jar_break", [
        _env(t, 0.003, dur, 6.0) * (
            0.45 * math.sin(2.0 * math.pi * 1480.0 * t) +
            0.40 * math.sin(2.0 * math.pi * 2120.0 * t) +
            0.35 * _marimba(t, 290.0)
        )
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # buy: wood placement clack + chime (0.24s)
    dur = 0.24
    _write_wav("buy", [
        (_env(t, 0.004, 0.10, 7.0) * _marimba(t, 280.0) * 0.7 +
         _env(t - 0.06, 0.005, 0.18, 4.8) * _marimba(max(0.0, t - 0.06), 783.99))
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # coin: clear two-note brass ring (0.22s)
    dur = 0.22
    _write_wav("coin", [
        (_env(t, 0.003, 0.12, 6.0) * _marimba(t, 987.77) * 0.7 +
         _env(t - 0.065, 0.003, 0.155, 5.2) * _marimba(max(0.0, t - 0.065), 1318.51))
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # pet: happy gentle critter trill (0.22s)
    dur = 0.22
    _write_wav("pet", [
        _env(t, 0.006, dur, 4.2) * _marimba(t, 587.33 + 220.0 * math.sin(math.pi * t / dur))
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # tea: cozy three-note harp welcome (0.44s)
    dur = 0.44
    tnotes = [(0.0, 523.25), (0.09, 659.25), (0.18, 783.99), (0.27, 1046.5)]
    _write_wav("tea", [
        sum(_env(t - st, 0.008, dur - st, 3.8) * _marimba(t - st, f) for st, f in tnotes)
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # win: warm storybook 4-note fanfare (0.60s)
    dur = 0.60
    wnotes = [(0.0, 523.25), (0.10, 659.25), (0.20, 783.99), (0.31, 1046.5)]
    _write_wav("win", [
        sum(_env(t - st, 0.008, dur - st, 3.4) * _marimba(t - st, f) for st, f in wnotes)
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])

    # lose: soft descending wooden cadence (0.38s)
    dur = 0.38
    lnotes = [(0.0, 440.0), (0.15, 349.23)]
    _write_wav("lose", [
        sum(_env(t - st, 0.01, dur - st, 4.0) * _marimba(t - st, f) for st, f in lnotes)
        for t in (i / RATE for i in range(int(RATE * dur)))
    ])


if __name__ == "__main__":
    make_all()
