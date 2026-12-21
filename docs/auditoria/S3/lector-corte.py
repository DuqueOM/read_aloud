"""Donde se corta y donde sigue una frase con una pausa larga (a 1x).

Uso: lector-corte.py captura.wav frase_pausada.wav
"""
import sys
import wave
from math import gcd

import numpy as np
from scipy.signal import fftconvolve, resample_poly

RATE = 48000


def load(path):
    with wave.open(path) as f:
        x = np.frombuffer(f.readframes(f.getnframes()), np.int16).astype(np.float64)
        rate = f.getframerate()
    k = gcd(RATE, rate)
    return resample_poly(x, RATE // k, rate // k) if rate != RATE else x


def find(phrase, part):
    dot = fftconvolve(phrase, part[::-1], "valid")
    energy = np.cumsum(np.r_[0.0, phrase * phrase])
    window = energy[len(part):] - energy[:-len(part)]
    # Un tramo casi mudo no puede ganar por dividir entre casi cero.
    norm = np.sqrt(np.maximum(window, window.max() * 1e-4) * (part @ part))
    i = int(np.argmax(dot / norm))
    return i, float((dot / norm)[i])


cap, phrase = load(sys.argv[1]), load(sys.argv[2])
sound = np.flatnonzero(np.abs(cap) > 1)
j = int(np.argmax(np.diff(sound)))
before, after, w = sound[j] + 1, sound[j + 1], RATE * 300 // 1000
a, ca = find(phrase, cap[before - w:before])
b, cb = find(phrase, cap[after:after + w])
print(f"silencio={(after - before) / RATE:.3f} s; llega a {(a + w) / 48:.1f} ms ({ca:.4f}); "
      f"sigue en {b / 48:.1f} ms ({cb:.4f}); diferencia={(b - a - w) / 48:+.1f} ms")
