"""Cuantos milisegundos del principio de cada inicio no llegan a Windows.

Uso: inicio-senal.py Captura.exe carpeta [--procesos 3] [--veces 8] [--frio] [--carga N]
     inicio-senal.py --probar      (comprueba el medidor, sin audio)

Cada proceso va dentro de Captura, que guarda lo que Windows recibe de el y, si es
uno solo, tambien lo que sale por el dispositivo. Si falta algo solo en la del
proceso, lo perdio la medida; si falta en las dos, no llego a sonar. Con varios a
la vez las senales se pisan en el dispositivo y solo vale la del proceso.
"""

import argparse
import os
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np
from scipy.signal import fftconvolve

RATE = 48000
W = 480  # 10 ms


def senal():
    t = np.arange(RATE) / RATE
    return 8000 * np.sin(2 * np.pi * (300 * t + 1700 * t * t))


def guarda(p, x):
    with wave.open(str(p), "wb") as f:
        f.setnchannels(1), f.setsampwidth(2), f.setframerate(RATE)
        f.writeframes(np.clip(x, -32768, 32767).astype("<i2").tobytes())


def carga(p):
    with wave.open(str(p)) as f:
        return np.frombuffer(f.readframes(f.getnframes()), "<i2").astype(float)


def mide(cap, x):
    """Por inicio: ms que faltan al principio, dentro y al final."""
    c = fftconvolve(cap, x[::-1], "valid")
    piso = 0.3 * c.max()
    out = []
    while c.max() > piso and len(out) < 1000:
        p = int(np.argmax(c))
        c[max(0, p - len(x)) : p + len(x)] = -1e30
        y = cap[p : p + len(x)]
        g = np.median([abs(y[i : i + W] @ x[i : i + W]) / (x[i : i + W] @ x[i : i + W]) for i in range(0, len(x), W)])
        # Un tramo esta si suena lo que toca y con su fuerza.
        bien = [(y[i : i + W] @ x[i : i + W]) / (x[i : i + W] @ x[i : i + W]) > 0.5 * g for i in range(0, len(x), W)]
        malos = [i for i, b in enumerate(bien) if not b]
        ini = next((i for i, b in enumerate(bien) if b), len(bien))
        fin = next((i for i, b in enumerate(reversed(bien)) if b), 0)
        out.append((p, ini * 10, (len(malos) - ini - fin) * 10, fin * 10))
    return sorted(out)


def probar():
    x = senal()
    hueco = np.zeros(RATE // 2)
    casos = []
    for falta in (0, 70, 10):
        y = 0.1 * x.copy()
        y[: falta * 48] = 0
        casos += [y, hueco]
    dentro = 0.1 * x.copy()
    dentro[20 * W : 24 * W] = 0
    r = mide(np.concatenate([hueco, *casos, dentro, hueco]), x)
    assert [v[1:] for v in r] == [(0, 0, 0), (70, 0, 0), (10, 0, 0), (0, 40, 0)], r
    print("medidor bien: distingue 0, 10 y 70 ms al empezar y 40 ms dentro")


# Aparte y sin numpy: cada proceso con OpenBLAS reserva cientos de MB.
OCUPA = "import time\nh = time.time() + %f\nwhile time.time() < h: sum(i * i for i in range(20000))"


def main():
    a = argparse.ArgumentParser()
    a.add_argument("captura", nargs="?")
    a.add_argument("carpeta", nargs="?")
    a.add_argument("--procesos", type=int, default=3)
    a.add_argument("--veces", type=int, default=8)
    a.add_argument("--frio", action="store_true")
    a.add_argument("--carga", type=int, default=0)
    a.add_argument("--probar", action="store_true")
    a = a.parse_args()
    if a.probar:
        return probar()
    d = Path(a.carpeta)
    d.mkdir(parents=True, exist_ok=True)
    x = senal()
    guarda(d / "senal.wav", x)
    guion = Path(__file__).with_name("inicio-senal.ps1")
    ps = [str(Path(os.environ["SystemRoot"], "System32/WindowsPowerShell/v1.0/powershell.exe")), "-NoProfile", "-ExecutionPolicy", "Bypass"]
    ps += ["-File", str(guion), "-Wav", str(d / "senal.wav"), "-Times", str(a.veces)] + (["-Cold"] if a.frio else [])
    trabajo = [subprocess.Popen([sys.executable, "-I", "-S", "-c", OCUPA % (8 + a.veces * 2.0)]) for _ in range(a.carga)]
    hijos = []
    for k in range(a.procesos):
        env = dict(os.environ, CAPTURA_WAV=str(d / f"proceso{k}.wav"))
        if a.procesos == 1:
            env["CAPTURA_SISTEMA"] = str(d / "dispositivo0.wav")
        hijos.append(subprocess.Popen([a.captura, *ps], env=env, stdout=open(d / f"p{k}.txt", "w"), stderr=subprocess.STDOUT))
    for h in hijos:
        h.wait()
    for t in trabajo:
        t.kill()
    for donde in ("proceso", "dispositivo") if a.procesos == 1 else ("proceso",):
        hallados = []
        for k in range(a.procesos):
            hallados += [(k, i + 1, *v[1:]) for i, v in enumerate(mide(carga(d / f"{donde}{k}.wav"), x))]
        # 10 ms al empezar es el borde de la propia captura.
        malos = [v for v in hallados if v[2] > 10 or v[3] or v[4] > 10]
        print(f"{donde}: {len(hallados)} inicios de {a.procesos * a.veces}, {len(malos)} con perdida; borde de 10 ms en {sum(v[2] == 10 for v in hallados)}")
        for v in malos:
            print("  proceso %d inicio %d: faltan %d ms al empezar, %d dentro, %d al final" % v)


if __name__ == "__main__":
    sys.exit(main())
