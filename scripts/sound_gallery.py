#!/usr/bin/env python3
"""Build an offline listening page. Optionally compare an older Sounds directory."""
import argparse
import base64
import io
import json
import math
import struct
import subprocess
import tempfile
import wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
DESIGNS = [
    ("Pebble", "A tiny wooden tap for everyday updates.", "#187364"),
    ("Bloom", "Soft electric keys for a finished task.", "#8d5873"),
    ("Clink", "Two glasses meeting in a toast.", "#316aa0"),
    ("Pop", "A quick, round water drop.", "#ac562e"),
    ("Success", "A rising pair of notes for a clean build.", "#46752a"),
    ("Failure", "A muted step down when a job needs care.", "#a34445"),
    ("Knock", "Two dry taps when someone needs you.", "#936317"),
    ("Drift", "An airy chord that fades into the room.", "#6754a3"),
]


def recording(path, reference=None):
    with tempfile.TemporaryDirectory() as d:
        wav = Path(d) / "clip.wav"
        subprocess.run(["afconvert", path, "-f", "WAVE", "-d", "LEI16", wav], check=True)
        with wave.open(str(wav), "rb") as source:
            assert source.getnchannels() == 1 and source.getsampwidth() == 2
            rate = source.getframerate()
            n = source.getnframes()
            samples = struct.unpack(f"<{n}h", source.readframes(n))
    # Attenuate louder legacy clips for a comfortable comparison.
    window = rate // 10
    power = max(sum(x*x for x in samples[i:i+window]) / window
                for i in range(0, n, window // 10))
    if reference and power > reference:
        samples = [round(x * math.sqrt(reference / power)) for x in samples]
    data = io.BytesIO()
    with wave.open(data, "wb") as dest:
        dest.setparams((1, 2, rate, 0, "NONE", ""))
        dest.writeframes(struct.pack(f"<{n}h", *samples))
    peak = max(map(abs, samples))
    bars = [max(map(abs, samples[i*n//80:(i+1)*n//80])) for i in range(80)]
    return dict(src="data:audio/wav;base64," + base64.b64encode(data.getvalue()).decode(),
                bars=[round(36 * (x / peak)**.56) for x in bars], ms=round(n*1000/rate)), power


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--compare", type=Path, help="Folder of older mono AIFFs")
    args = parser.parse_args()
    cues = []
    for name, description, color in DESIGNS:
        filename = name + ".aiff"
        clip, power = recording(HERE.parent / "Sounds" / filename)
        cue = dict(name=name, description=description, color=color, clip=clip)
        if args.compare and (args.compare / filename).is_file():
            cue["old"], _ = recording(args.compare / filename, power)
        cues.append(cue)
    template = (HERE / "sound_gallery.html").read_text()
    args.output.write_text(template.replace("__CUES__", json.dumps(cues)))


if __name__ == "__main__":
    main()
