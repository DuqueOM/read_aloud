"""Vigilancia de la voz en los WAV que genera Qwen.

Un cambio de voz a mitad de una frase no se nota en la frase entera: se compara
cada ventana de dos segundos con la referencia de la voz y vale la peor. El
umbral es de cada voz y se mide antes (`identidad.json` en su carpeta, lo
escribe docs/auditoria/T2/identidad_calibrar.py). Sin ese archivo no hay
vigilancia: un umbral de otra voz no sirve.
"""

import json
from collections.abc import Callable
from pathlib import Path

import numpy as np

VENTANA_S = 2.0
PASO_S = 1.0
MINIMO_S = 1.5  # lo mas corto que se puede calibrar (ver leer_minimo)
MAX_REPETIDAS = 2  # frases por grupo: una mala racha no deja la lectura sin audio


def leer_umbral(carpeta: Path) -> float | None:
    """El umbral calibrado de la voz, o None si falta o no es valido."""
    try:
        datos = json.loads((carpeta / "identidad.json").read_text(encoding="utf-8"))
        umbral = float(datos["umbral"])
        if datos["ventana_s"] != VENTANA_S or not 0 < umbral < 1:
            return None
        return umbral
    except (OSError, ValueError, TypeError, KeyError):
        return None


def leer_minimo(carpeta: Path) -> float:
    """Desde que duracion se mide una frase. Menos de dos segundos, solo si la
    calibracion de esa voz comprobo que el mismo umbral sirve."""
    try:
        minimo = float(json.loads((carpeta / "identidad.json").read_text(encoding="utf-8"))["minimo_s"])
        return minimo if MINIMO_S <= minimo <= VENTANA_S else VENTANA_S
    except (OSError, ValueError, TypeError, KeyError):
        return VENTANA_S


def ventanas(audio: np.ndarray, tasa: int, minimo: float = VENTANA_S) -> list[np.ndarray]:
    """Ventanas con voz, sin el silencio de los extremos. Vacia si es corto.
    Entre `minimo` y dos segundos, la frase entera es la unica ventana."""
    voz = np.flatnonzero(np.abs(audio) > 0.02 * np.max(np.abs(audio), initial=0.0))
    if not voz.size:
        return []
    audio = audio[voz[0] : voz[-1] + 1]
    largo, paso = int(VENTANA_S * tasa), int(PASO_S * tasa)
    if len(audio) < largo:
        return [audio] if len(audio) >= int(minimo * tasa) else []
    return [audio[i : i + largo] for i in [*range(0, len(audio) - largo, paso), len(audio) - largo]]


def peor_parecido(
    audio: np.ndarray,
    tasa: int,
    parecidos: Callable[[list[np.ndarray], int], list[float]],
    minimo: float = VENTANA_S,
) -> float | None:
    """El parecido de la peor ventana. None es que no se pudo saber."""
    trozos = ventanas(audio, tasa, minimo)
    valores = parecidos(trozos, tasa) if trozos else []
    return min(valores) if valores and all(np.isfinite(valores)) else None


def agudos_db(audio: np.ndarray, tasa: int) -> float:
    """Energia de 4 a 8 kHz frente al total. Solo para el registro: ayuda a
    distinguir despues una toma opaca de la voz correcta de un cambio de voz."""
    if not len(audio):
        return float("nan")
    potencia = np.abs(np.fft.rfft(audio)) ** 2
    hz = np.fft.rfftfreq(len(audio), 1 / tasa)
    return float(
        10 * np.log10((potencia[(hz >= 4000) & (hz < 8000)].sum() + 1e-12) / (potencia[hz >= 100].sum() + 1e-12))
    )


def vigilar(
    indices: list[int],
    umbral: Callable[[int], float | None],
    medir: Callable[[int], float | None],
    repetir: Callable[[int], float | None],
) -> tuple[list[int], int]:
    """Repite una vez cada frase dudosa y devuelve las que siguen dudosas.

    `repetir` genera otra toma, se queda con la mejor de las dos y devuelve su
    parecido (None si la nueva no sirvio). El segundo valor es cuantas repitio.
    """
    dudosas, repetidas = [], 0
    for i in indices:
        minimo = umbral(i)
        valor = medir(i) if minimo is not None else None
        if minimo is None or valor is None or valor >= minimo:
            continue
        if repetidas < MAX_REPETIDAS:
            repetidas += 1
            nuevo = repetir(i)
            if nuevo is not None and nuevo >= minimo:
                continue
        dudosas.append(i)
    return dudosas, repetidas
