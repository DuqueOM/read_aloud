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


def ventanas(audio: np.ndarray, tasa: int) -> list[np.ndarray]:
    """Ventanas con voz, sin el silencio de los extremos. Vacia si es corto."""
    voz = np.flatnonzero(np.abs(audio) > 0.02 * np.max(np.abs(audio), initial=0.0))
    if not voz.size:
        return []
    audio = audio[voz[0] : voz[-1] + 1]
    largo, paso = int(VENTANA_S * tasa), int(PASO_S * tasa)
    if len(audio) < largo:
        return []
    return [audio[i : i + largo] for i in [*range(0, len(audio) - largo, paso), len(audio) - largo]]


def peor_parecido(
    audio: np.ndarray, tasa: int, parecidos: Callable[[list[np.ndarray], int], list[float]]
) -> float | None:
    """El parecido de la peor ventana. None es que no se pudo saber."""
    trozos = ventanas(audio, tasa)
    valores = parecidos(trozos, tasa) if trozos else []
    return min(valores) if valores and all(np.isfinite(valores)) else None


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
