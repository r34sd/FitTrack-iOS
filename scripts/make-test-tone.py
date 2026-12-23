#!/usr/bin/env python3
"""Write a 3-second 440 Hz WAV file, used to test song transfers."""
import math
import struct
import sys
import wave

path = sys.argv[1] if len(sys.argv) > 1 else "/tmp/FitTrack Test Tone.wav"
rate = 44100
with wave.open(path, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(rate)
    w.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(2 * math.pi * 440 * i / rate))) for i in range(rate * 3)))
print("wrote", path)
