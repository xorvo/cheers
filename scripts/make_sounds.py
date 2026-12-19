#!/usr/bin/env python3
"""Render the Cheers instruments to mono 16-bit AIFF. Python standard library only."""

import math
import random
import struct
from pathlib import Path

RATE = 44100
DIRECTORY = Path(__file__).resolve().parents[1] / "Sounds"

# Resonant modes: frequency ratio, level, decay relative to the body.
# The upper modes die early so that only the soft fundamental hangs in the air.
WOOD = [(1, 1, 1), (1.997, .28, .55), (3.89, .33, .23), (6.34, .11, .18)]
FELT = [(1, 1, 1), (2.002, .37, .7), (3.01, .10, .36), (4.01, .05, .22)]
TINE = [(1, 1, 1), (1.004, .26, .72), (2, .24, .65), (4.02, .17, .22), (5.96, .09, .12)]
GLASS = [(1, 1, 1), (1.003, .32, .87), (2.68, .41, .44), (4.53, .23, .22), (6.83, .09, .14)]
AIR = [(1, 1, 1), (.995, .42, 1), (2.01, .25, .8), (3, .09, .6)]


class Cue:
    def __init__(self, duration, room=.1):
        self.samples = [0.] * round(RATE * duration)
        self.room = room
        self.rng = random.Random(41)

    def note(self, start, pitch, voice, level, decay, attack=.004, bend=.008, touch=.05):
        """Strike a MIDI note. Times in seconds, bend is initial fractional pitch offset."""
        hz = 440 * 2 ** ((pitch - 69) / 12)
        offset = round(start * RATE)
        count = len(self.samples) - offset
        for ratio, gain, life in voice:
            tau = decay * life
            phase = self.rng.uniform(-.6, .6)
            # A struck tine starts with a metallic buzz, then settles.
            buzz = .69 if voice is TINE and ratio == 1 else 0
            for i in range(min(count, round(11 * tau * RATE))):
                t = i / RATE
                # Integrate an exponential slide back to the tuned frequency.
                clock = t + bend * .021 * (1 - math.exp(-t / .021))
                env = (1 - math.exp(-t / attack)) ** 2 * math.exp(-t / tau)
                angle = math.tau * hz * ratio * clock + phase
                if buzz:
                    angle += buzz * math.exp(-t / .029) * math.sin(3.02 * angle)
                self.samples[offset + i] += level * gain * env * math.sin(angle)

        # Very short band-limited contact noise from the mallet.
        fast = slow = 0.
        for i in range(min(count, round(.09 * RATE))):
            t = i / RATE
            fast += .4 * (self.rng.uniform(-1, 1) - fast)
            slow += .09 * (fast - slow)
            env = (1 - math.exp(-t / .001)) * math.exp(-t / .008)
            self.samples[offset + i] += level * touch * env * (fast - slow)

    def brush(self, start, level, decay):
        """A soft sweep of filtered noise under a swelling chord."""
        fast = slow = 0.
        offset = round(start * RATE)
        for i in range(len(self.samples) - offset):
            t = i / RATE
            fast += .24 * (self.rng.uniform(-1, 1) - fast)
            slow += .14 * (fast - slow)
            env = (1 - math.exp(-t / .058)) ** 2 * math.exp(-t / decay)
            self.samples[offset + i] += level * env * (fast - slow)

    def render(self, rms):
        # Short, diffuse reflections. Each tap reads the dry signal only.
        wet = self.samples.copy()
        for tap in range(22):
            delay = round(RATE * (.013 + .005 * tap + self.rng.uniform(-.002, .002)))
            gain = self.room * (-1) ** tap * math.exp(-tap / 8)
            for i in range(delay, len(wet)):
                wet[i] += gain * self.samples[i - delay]

        fade = round(.055 * RATE)
        for i in range(fade):
            wet[-1 - i] *= .5 - .5 * math.cos(math.pi * i / fade)
        # Match the loudest 100 ms rather than boosting short transients.
        size = RATE // 10
        power = max(sum(v*v for v in wet[i:i+size]) / size
                    for i in range(0, len(wet), size // 10))
        scale = min(rms / math.sqrt(power), .51 / max(map(abs, wet)))
        return [round(v * scale * 32767) for v in wet]


def pebble():
    cue = Cue(.41, .055)
    cue.note(0, 64, WOOD, 1, .043, .0015, .085, .55)
    cue.note(.008, 71, WOOD, .38, .025, .0016, -.035, .31)
    cue.note(.026, 76, FELT, .32, .056, .005, -.025)
    return cue.render(.085)


def bloom():
    cue = Cue(1.18, .13)
    cue.note(0, 50, FELT, .74, .23, .011)
    cue.note(.012, 57, AIR, .78, .23, .038)
    cue.note(.04, 66, TINE, .72, .17)
    cue.note(.138, 76, TINE, .52, .136, .007, -.016)
    cue.note(.174, 81, AIR, .36, .185, .049)
    cue.brush(.06, .16, .139)
    return cue.render(.126)


def clink():
    cue = Cue(.82, .11)
    cue.note(0, 76, GLASS, .82, .097, .0018, .006, .18)
    cue.note(.096, 83, GLASS, .65, .124, .002, -.006, .13)
    cue.note(.102, 95, GLASS, .17, .077, .003)
    cue.note(.098, 64, FELT, .53, .105, .005)
    return cue.render(.097)


def pop():
    cue = Cue(.29, .035)
    cue.note(0, 57, FELT, 1, .032, .0018, 1.75, .1)
    cue.note(.009, 74, TINE, .32, .024, .002, -.48)
    return cue.render(.09)


def success():
    cue = Cue(.87, .097)
    cue.note(0, 62, FELT, .72, .15, .006)
    cue.note(.005, 69, TINE, .83, .086, .003)
    cue.note(.111, 78, TINE, .73, .125, .005, -.014)
    cue.note(.125, 74, AIR, .64, .142, .025)
    return cue.render(.123)


def failure():
    cue = Cue(.79, .064)
    cue.note(0, 69, WOOD, .62, .066, .002, .014, .18)
    cue.note(0, 57, FELT, .73, .095)
    cue.note(.154, 65, FELT, .76, .11, .006, .035)
    cue.note(.156, 53, TINE, .57, .104, .008)
    return cue.render(.123)


def knock():
    cue = Cue(.46, .048)
    for start, pitch, level in [(0, 61, .69), (.104, 63, 1)]:
        cue.note(start, pitch, WOOD, level, .036, .001, .035, .95)
        cue.note(start, pitch + 12, WOOD, level * .31, .022, .001)
    return cue.render(.105)


def drift():
    cue = Cue(1.36, .15)
    cue.note(0, 59, AIR, .95, .29, .045, -.08, 0)
    cue.note(.016, 66, AIR, .73, .263, .067, -.04, 0)
    cue.note(.063, 73, AIR, .51, .24, .088, -.03, 0)
    cue.note(.193, 78, GLASS, .20, .192, .024, -.025, 0)
    cue.brush(0, .24, .22)
    return cue.render(.093)


def write_aiff(path, samples):
    # Uncompressed AIFF. The sample rate is an 80-bit extended float.
    rate = struct.pack(">HQ", 16383 + 15, RATE << 48)
    comm = struct.pack(">4sIhIh", b"COMM", 18, 1, len(samples), 16) + rate
    pcm = struct.pack(f">{len(samples)}h", *samples)
    data = struct.pack(">4sIII", b"SSND", len(pcm) + 8, 0, 0) + pcm
    path.write_bytes(struct.pack(">4sI4s", b"FORM", len(comm) + len(data) + 4, b"AIFF") + comm + data)


if __name__ == "__main__":
    DIRECTORY.mkdir(exist_ok=True)
    for design in (pebble, bloom, clink, pop, success, failure, knock, drift):
        target = DIRECTORY / (design.__name__.title() + ".aiff")
        write_aiff(target, design())
        print(target.name)
