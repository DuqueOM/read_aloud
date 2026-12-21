"""Busca cada frase sintetizada dentro de lo que recibio Windows (a 1x).

Uso: lector-analiza.py captura.wav carpeta_con_ra_*.wav
Mide el parecido de la frase entera y de sus bordes, y el hueco entre frases.
"""
import re
import sys
import wave
from math import gcd
from pathlib import Path

import numpy as np
from scipy.signal import fftconvolve, resample_poly

RATE = 48000


def load(path):
    with wave.open(str(path)) as f:
        x = np.frombuffer(f.readframes(f.getnframes()), np.int16).astype(np.float64)
        rate = f.getframerate()
    k = gcd(RATE, rate)
    return resample_poly(x, RATE // k, rate // k) if rate != RATE else x


def corr(a, b):
    d = np.sqrt((a @ a) * (b @ b))
    return float(a @ b / d) if d else 0.0


cap = load(sys.argv[1])
parts = {}
for path in Path(sys.argv[2]).glob("ra_*.wav"):
    m = re.match(r"ra_\d+_(\d+)_(\d+)", path.name)
    if m:
        parts[(int(m[1]), int(m[2]))] = path
gen = max(g for g, _ in parts)
at, prev, bad = 0, None, 0
for (g, i), path in sorted(parts.items()):
    if g != gen:
        continue
    x = load(path)
    lo = max(0, at - RATE // 2)
    zone = cap[lo:]
    if len(zone) < len(x) // 2:
        print(f"{i:3d} fuera de la captura"); bad += 1; continue
    zone = np.pad(zone, (0, max(0, len(x) - len(zone))))
    pos = lo + int(np.argmax(fftconvolve(zone, x[::-1], "valid")))
    y = np.pad(cap[pos:pos + len(x)], (0, max(0, pos + len(x) - len(cap))))
    voiced = np.flatnonzero(np.abs(x) > np.abs(x).max() * 0.02)
    a, b, w = voiced[0], voiced[-1], RATE // 20
    whole, head, tail = corr(x, y), corr(x[a:a + w], y[a:a + w]), corr(x[b - w:b], y[b - w:b])
    gap = "" if prev is None else f" union={1000 * (pos - prev) / RATE:+8.1f} ms"
    # Un tramo mudo en la captura donde la frase tiene voz es audio perdido.
    n = len(x) // 480
    ex = np.sqrt((x[:n * 480].reshape(n, 480) ** 2).mean(1))
    ey = np.sqrt((y[:n * 480].reshape(n, 480) ** 2).mean(1))
    lost = int(((ex > ex.max() * 0.05) & (ey < ey.max() * 0.005)).sum()) * 10
    ok = whole > 0.98 and head > 0.95 and tail > 0.95 and lost == 0
    bad += not ok
    print(f"{i:3d} inicio={pos / RATE:7.3f} s dura={len(x) / RATE:6.3f} parecido={whole:.4f} principio={head:.4f} final={tail:.4f} perdido={lost} ms{gap}{'' if ok else '  <--'}")
    at = prev = pos + len(x)
print(("OK" if not bad else "FALLA"), f"{bad} frases con diferencias de {sum(g == gen for g, _ in parts)}")
