"""Writes the television intro's sound (android/app/src/main/res/raw/intro.ogg).

An original two-beat cue: a soft, plucked upbeat as the mark first pulses,
then a low bloom under an open D chord as it pulses again. Needs ffmpeg.
"""
import array
import math
import random
import subprocess
import tempfile
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "android/app/src/main/res/raw/intro.ogg"
RATE = 48000
LENGTH = 2.0
# Matches the pulses in lib/ui/components/launch_intro.dart.
SECOND = 0.24

random.seed(7)
left = [0.0] * int(RATE * LENGTH)
right = list(left)


def note(start, freq, level, attack, decay, pan=0.0, partials=(1.0, 0.35, 0.12), detune=0.0):
    first = int(start * RATE)
    for i in range(first, len(left)):
        t = (i - first) / RATE
        envelope = min(1.0, t / attack) * math.exp(-t / decay)
        if t > attack and envelope < 1e-4:
            break
        value = sum(
            strength * math.exp(-t * n / decay) * math.sin(2 * math.pi * freq * (n + 1) * (1 + detune) * t)
            for n, strength in enumerate(partials)
        )
        left[i] += level * envelope * value * (1 - pan)
        right[i] += level * envelope * value * (1 + pan)


def thump(start, high, low, level, decay):
    """A drum-like body whose pitch settles from [high] to [low]."""
    phase = 0.0
    first = int(start * RATE)
    for i in range(first, len(left)):
        t = (i - first) / RATE
        phase += 2 * math.pi * (low + (high - low) * math.exp(-t / 0.03)) / RATE
        value = level * min(1.0, t / 0.003) * math.exp(-t / decay) * math.sin(phase)
        left[i] += value
        right[i] += value


def brush(start, level, decay):
    """Soft filtered noise, the ribbon catching."""
    first, held = int(start * RATE), 0.0
    for i in range(first, min(len(left), first + int(RATE * decay * 6))):
        t = (i - first) / RATE
        held += 0.12 * (random.uniform(-1, 1) - held)
        value = level * min(1.0, t / 0.01) * math.exp(-t / decay) * held
        left[i] += value
        right[i] += value


brush(0.0, 0.5, 0.04)
note(0.0, 220.00, 0.22, 0.004, 0.16)
note(0.0, 293.66, 0.12, 0.004, 0.14, pan=0.2)
thump(SECOND, 120, 55, 0.6, 0.28)
brush(SECOND, 0.35, 0.09)
for freq, level, pan in ((73.42, 0.2, 0), (146.83, 0.2, -0.2), (220.00, 0.16, 0.25),
                         (369.99, 0.1, -0.35), (587.33, 0.06, 0.35)):
    note(SECOND, freq, level, 0.02, 0.5, pan=pan)
    note(SECOND, freq, level * 0.6, 0.05, 0.6, pan=-pan, detune=0.003)

fade = int(RATE * 0.25)
for i in range(fade):
    left[-1 - i] *= i / fade
    right[-1 - i] *= i / fade
peak = max(map(abs, left + right))
scale = 32767 * 0.6 / peak
samples = array.array("h", (int(v * scale) for pair in zip(left, right) for v in pair))

with tempfile.TemporaryDirectory() as folder:
    raw = Path(folder) / "intro.wav"
    with wave.open(str(raw), "wb") as file:
        file.setnchannels(2)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(samples.tobytes())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", raw, "-c:a", "libopus", "-b:a", "96k", OUT], check=True)
