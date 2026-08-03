#!/usr/bin/env python3
"""Synthesize the bundled cheers notification sounds.

Pure-stdlib additive synthesis -> WAV, then afconvert (built into macOS)
converts to AIFF in Sounds/. Regenerate with:  python3 scripts/make_sounds.py

Sounds:
  Clink    two glass strikes, slightly offset — the cheers signature
  Success  rising three-note bell arpeggio
  Failure  soft descending minor tone
  Pop      short rounded pop
"""

import math
import os
import struct
import subprocess
import tempfile
import wave

RATE = 44100


def silence(duration):
    return [0.0] * int(RATE * duration)


def mix(base, overlay, at):
    """Mix overlay into base starting at `at` seconds, growing base if needed."""
    start = int(RATE * at)
    end = start + len(overlay)
    if end > len(base):
        base.extend([0.0] * (end - len(base)))
    for i, sample in enumerate(overlay):
        base[start + i] += sample
    return base


def partial(freq, duration, amp, decay, phase=0.0):
    """One exponentially decaying sine partial."""
    n = int(RATE * duration)
    two_pi_f = 2 * math.pi * freq
    return [
        amp * math.exp(-decay * t) * math.sin(two_pi_f * t + phase)
        for t in (i / RATE for i in range(n))
    ]


def glass_strike(duration=0.6, detune=1.0):
    """Bright inharmonic partials — sounds like striking a wine glass."""
    strike = silence(duration)
    # (freq, amp, decay) — inharmonic ratios typical of struck glass
    for freq, amp, decay in [
        (1900, 0.9, 9.0),
        (2950, 0.6, 11.0),
        (4620, 0.45, 14.0),
        (6310, 0.25, 18.0),
        (8140, 0.12, 22.0),
    ]:
        mix(strike, partial(freq * detune, duration, amp, decay), 0.0)
    return strike


def bell_note(freq, duration=0.9):
    """Warm bell: fundamental plus a stretched partial and a soft octave."""
    note = silence(duration)
    mix(note, partial(freq, duration, 0.8, 5.0), 0.0)
    mix(note, partial(freq * 2.76, duration, 0.25, 9.0), 0.0)
    mix(note, partial(freq * 2.0, duration, 0.15, 6.0), 0.0)
    return note


def make_clink():
    sound = silence(0.9)
    mix(sound, glass_strike(), 0.0)
    mix(sound, glass_strike(detune=1.017), 0.13)  # the second glass
    return sound


def make_success():
    sound = silence(1.2)
    for i, freq in enumerate([1046.5, 1318.5, 1568.0]):  # C6 E6 G6
        mix(sound, bell_note(freq), i * 0.11)
    return sound


def make_failure():
    sound = silence(1.1)
    # G4 -> Eb4, soft sine with a whisper of second harmonic
    for i, freq in enumerate([392.0, 311.1]):
        note = silence(0.8)
        mix(note, partial(freq, 0.8, 0.8, 4.0), 0.0)
        mix(note, partial(freq * 2, 0.8, 0.12, 6.0), 0.0)
        mix(sound, note, i * 0.22)
    return sound


def make_pop():
    sound = silence(0.25)
    # Quick downward pitch sweep with a fast decay
    n = int(RATE * 0.12)
    phase = 0.0
    sweep = []
    for i in range(n):
        t = i / RATE
        freq = 420 * math.exp(-14 * t) + 70
        phase += 2 * math.pi * freq / RATE
        sweep.append(0.9 * math.exp(-28 * t) * math.sin(phase))
    mix(sound, sweep, 0.0)
    return sound


def write_aiff(samples, name, out_dir):
    # Normalize to -3 dBFS and apply a short fade-out to avoid clicks.
    peak = max(abs(s) for s in samples) or 1.0
    gain = 0.7 / peak
    fade = int(RATE * 0.03)
    total = len(samples)
    normalized = []
    for i, s in enumerate(samples):
        v = s * gain
        if total - i < fade:
            v *= (total - i) / fade
        normalized.append(v)

    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        wav_path = tmp.name
    with wave.open(wav_path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(
            b"".join(struct.pack("<h", int(max(-1.0, min(1.0, v)) * 32767)) for v in normalized)
        )

    out = os.path.join(out_dir, f"{name}.aiff")
    subprocess.run(
        ["afconvert", wav_path, "-f", "AIFF", "-d", "BEI16", out],
        check=True,
    )
    os.unlink(wav_path)
    print(f"  {out} ({os.path.getsize(out) // 1024} KB)")


def main():
    out_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Sounds")
    os.makedirs(out_dir, exist_ok=True)
    print("Generating sounds:")
    write_aiff(make_clink(), "Clink", out_dir)
    write_aiff(make_success(), "Success", out_dir)
    write_aiff(make_failure(), "Failure", out_dir)
    write_aiff(make_pop(), "Pop", out_dir)
    print("Done. Audition with: afplay Sounds/Clink.aiff")


if __name__ == "__main__":
    main()
