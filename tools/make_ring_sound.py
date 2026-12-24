#!/usr/bin/env python3
"""python3 tools/make_ring_sound.py -> Resources/Sounds/Ring.wav, the sound of the notification that rings the iPhone.

Our own two-tone ring, computed here. 29 s, because iOS plays at most 30; mu-law at 8 kHz keeps it small.
"""
import math
import pathlib
import struct

RATE, SECONDS = 8000, 29
TONES = (1760.0, 2349.3)  # alternating 20 times a second
BURSTS = ((0.0, 0.4), (0.5, 0.9))  # within each second and a half
PERIOD, EDGE = 1.5, 0.005


def level(t: float) -> float:
    at = t % PERIOD
    for start, end in BURSTS:
        if start <= at < end:
            fade = min(1.0, (at - start) / EDGE, (end - at) / EDGE)
            return fade * math.sin(2 * math.pi * TONES[int(at * 20) % 2] * t)
    return 0.0


def mu_law(value: float) -> int:
    sample = int(abs(value) * 32000) + 132
    exponent = sample.bit_length() - 8
    sign = 0x80 if value < 0 else 0
    return ~(sign | exponent << 4 | (sample >> exponent + 3) & 0x0F) & 0xFF


data = bytes(mu_law(level(n / RATE)) for n in range(RATE * SECONDS))


def chunk(name: bytes, body: bytes) -> bytes:
    return name + struct.pack("<I", len(body)) + body + b"\0" * (len(body) % 2)


wave = (b"WAVE" + chunk(b"fmt ", struct.pack("<HHIIHHH", 7, 1, RATE, RATE, 1, 8, 0))
        + chunk(b"fact", struct.pack("<I", len(data))) + chunk(b"data", data))
target = pathlib.Path(__file__).resolve().parent.parent / "Resources/Sounds/Ring.wav"
target.parent.mkdir(parents=True, exist_ok=True)
target.write_bytes(chunk(b"RIFF", wave))
