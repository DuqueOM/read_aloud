"""Busca cada trozo de 60 ms con voz dentro de lo que recibio Windows (a 1x).

Uso: lector-cobertura.py carpeta (la de lector-fisico.ps1 -Keep: captura.wav y ra_*.wav)
Sirve cuando una frase se corta y sigue: dice que falta y cuanto se repite.
"""

import sys
import wave
import re
import glob
import numpy as np
from scipy.signal import fftconvolve, resample_poly
from math import gcd


def load(p):
    with wave.open(p) as f:
        x = np.frombuffer(f.readframes(f.getnframes()), np.int16).astype(float)
        r = f.getframerate()
    k = gcd(48000, r)
    return resample_poly(x, 48000 // k, r // k) if r != 48000 else x


d = sys.argv[1]
cap = load(d + "/captura.wav")
c2 = np.concatenate([[0], np.cumsum(cap**2)])
W = 2880
tot = mal = 0
for f in sorted(f for f in glob.glob(d + "/ra_*.wav") if re.search(r"ra_\d+_1_\d+(_r0)?\.wav$", f)):
    x = load(f)
    lim = (x[: len(x) // W * W] ** 2).reshape(-1, W).mean(1).max() * 0.003
    pos = []
    for i in range(0, len(x) - W + 1, W):
        y = x[i : i + W]
        if (y**2).mean() < lim:
            continue
        n = fftconvolve(cap, y[::-1], "valid") / np.sqrt((y @ y) * (c2[W:] - c2[:-W]) + 1e3)
        p = int(np.argmax(n))
        tot += 1
        pos.append((i, p, n[p]))
        if n[p] < 0.9:
            mal += 1
            print(f"  sin encontrar en {f[-14:]} a {i / 48:.0f} ms (parecido {n[p]:.2f})")
    s = [(i / 48, (p - i) / 48) for i, p, v in pos if v >= 0.9]
    j = [(round(a[0]), round(b[1] - a[1])) for a, b in zip(s, s[1:]) if abs(b[1] - a[1]) > 2]
    print(f[-14:], "trozos", len(pos), "cambios de desfase (ms de la frase, ms)", j)
print("trozos con voz", tot, "sin encontrar", mal)
