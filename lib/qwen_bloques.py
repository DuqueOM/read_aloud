"""Lectura por bloques con Qwen3-TTS (docs/adr/0021): las frases seguidas de un
parrafo se generan como un solo texto, para que el tono siga de una a otra, y
el audio se corta despues en sus pausas, un WAV por frase.

Todos los bloques parten de la misma ancla: una frase corta leida por la propia
voz, que se genera una vez por voz e idioma y se guarda. Encadenar cada bloque
con el anterior quitaba algunos saltos mas, pero la voz iba bajando de parrafo
en parrafo y no se podian generar dos a la vez.

Lo que no usa el modelo se prueba en tests/test_qwen_bloques.py.
"""

from __future__ import annotations

import hashlib
import re
from pathlib import Path

import numpy as np

TEMPERATURA = 0.7
CUADRO_S = 0.02
PAUSA_MINIMA_S = 0.08
# A veces la voz no para en un punto, o para mas en una coma, y uno de cada
# veinte o treinta cortes cae una o dos palabras antes o despues. Donde el
# silencio es mas corto que esto no se agrega pausa: la voz sigue de largo, como
# salio, y un corte corrido no se oye.
PAUSA_CLARA_S = 0.15

FRASES_ANCLA = {
    "es": [
        "Casi siempre tomo el primer tren porque la estación está tranquila a esa hora de la mañana.",
        "Me dijo que la tienda de la esquina va a estar cerrada hasta fin de mes.",
        "Acercamos la mesa a la ventana para que todos pudieran ver el jardín.",
        "Si sigues por esta calle unos diez minutos, vas a encontrar el correo a la izquierda.",
        "Llevan años trabajando en el mismo proyecto y todavía lo disfrutan.",
        "La carta llegó el martes, pero nadie la abrió hasta el fin de semana.",
    ],
    "en": [
        "I usually take the early train because the station is quiet at that hour of the morning.",
        "She told me that the shop on the corner will be closed until the end of the month.",
        "We moved the table closer to the window so that everyone could see the garden.",
        "If you follow this street for ten minutes, you will find the post office on your left.",
        "They have been working on the same project for years, and they still enjoy it.",
        "The letter arrived on Tuesday, but nobody opened it until the weekend.",
    ],
}


UNIDADES = {
    "es": (
        "cero uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece catorce quince dieciséis "
        "diecisiete dieciocho diecinueve veinte veintiuno veintidós veintitrés veinticuatro veinticinco "
        "veintiséis veintisiete veintiocho veintinueve"
    ).split(),
    "en": (
        "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen "
        "seventeen eighteen nineteen"
    ).split(),
}
DECENAS = {
    "es": "treinta cuarenta cincuenta sesenta setenta ochenta noventa".split(),
    "en": "twenty thirty forty fifty sixty seventy eighty ninety".split(),
}
CENTENAS_ES = (
    "ciento doscientos trescientos cuatrocientos quinientos seiscientos setecientos ochocientos novecientos".split()
)

# Un entero con ceros delante (0027), que no sea parte de una fecha, una hora,
# un decimal, un telefono ni un codigo con letras.
CON_CEROS = re.compile(r"(?<![\w.,:/+])(?<!\d-)0\d{1,7}(?!\w|[.,:/-]\d)")
# El numero que abre la frase como etiqueta: "27, Perfiles", "3. Problemas".
ETIQUETA = re.compile(r"""^([\s"'«“(\[¿¡]*)([1-9]\d{0,5})(?=\s*(?:[,.:](?!\d)|[;)\]]|$)|\s+[-–—]\s)""")


def en_palabras(n: int, idioma: str) -> str:
    """Un entero de 0 a 999999, en espanol o en ingles."""
    unidades, decenas = UNIDADES[idioma], DECENAS[idioma]
    if n < len(unidades):
        return unidades[n]
    if idioma == "en":
        if n < 100:
            return decenas[n // 10 - 2] + (f"-{unidades[n % 10]}" if n % 10 else "")
        base, nombre = (100, "hundred") if n < 1000 else (1000, "thousand")
        resto = f" {en_palabras(n % base, idioma)}" if n % base else ""
        return f"{en_palabras(n // base, idioma)} {nombre}{resto}"
    if n < 100:
        return decenas[n // 10 - 3] + (f" y {unidades[n % 10]}" if n % 10 else "")
    if n == 100:
        return "cien"
    if n < 1000:
        return CENTENAS_ES[n // 100 - 1] + (f" {en_palabras(n % 100, idioma)}" if n % 100 else "")
    miles = re.sub("veintiuno$", "veintiún", en_palabras(n // 1000, idioma))
    miles = "mil" if n < 2000 else re.sub("uno$", "un", miles) + " mil"
    return miles + (f" {en_palabras(n % 1000, idioma)}" if n % 1000 else "")


def para_decir(texto: str, idioma: str) -> str:
    """El texto, con los numeros que la voz confunde escritos en palabras.

    "0027, Perfiles" salia "Top 27", "D 27" o un balbuceo, y "27, Perfiles"
    a veces sin el numero; en palabras sale bien. Los demas, con cifras, los
    dice bien. Solo en los idiomas medidos."""
    if idioma not in UNIDADES:
        return texto

    def ceros(m: re.Match) -> str:
        cifras = m.group()
        resto = cifras.lstrip("0")
        dichos = [UNIDADES[idioma][0]] * (len(cifras) - len(resto))
        if len(resto) > 6:
            dichos += [UNIDADES[idioma][int(c)] for c in resto]
        elif resto:
            dichos.append(en_palabras(int(resto), idioma))
        return " ".join(dichos)

    texto = CON_CEROS.sub(ceros, texto)
    return ETIQUETA.sub(lambda m: m.group(1) + en_palabras(int(m.group(2)), idioma), texto)


def juntar(ordenes: list[dict]) -> list[list[int]]:
    """Los indices de las ordenes, en bloques: las seguidas con el mismo
    `bloque`, voz e idioma."""
    grupos: list[list[int]] = []
    anterior = None
    for i, orden in enumerate(ordenes):
        clave = (orden.get("bloque"), orden.get("voz"), orden.get("lang"))
        if grupos and clave == anterior:
            grupos[-1].append(i)
        else:
            grupos.append([i])
        anterior = clave
    return grupos


def pausas(audio: np.ndarray, tasa: int) -> list[tuple[float, float]]:
    """Los silencios internos: (centro, largo), en segundos."""
    n = int(CUADRO_S * tasa)
    if len(audio) < 4 * n:
        return []
    nivel = np.sqrt((audio[: len(audio) // n * n].reshape(-1, n) ** 2).mean(1))
    callado = nivel < max(float(np.percentile(nivel, 95)) * 0.06, 1e-4)
    salida = []
    i = 0
    while i < len(callado):
        if not callado[i]:
            i += 1
            continue
        j = i
        while j < len(callado) and callado[j]:
            j += 1
        largo = (j - i) * CUADRO_S
        if largo >= PAUSA_MINIMA_S and i > 3 and j < len(callado) - 3:
            salida.append(((i + j) / 2 * CUADRO_S, largo))
        i = j
    return salida


def cortes(audio: np.ndarray, tasa: int, textos: list[str]) -> list[tuple[float, float]] | None:
    """Donde empieza cada frase menos la primera, en segundos, y lo que dura ahi
    el silencio. Entre todas las
    pausas elige las que mejor cuadran, en orden, con lo que deberia durar cada
    frase por sus letras y con lo larga que es la pausa. None si no hay
    pausas para todas o alguna frase quedaria imposible."""
    faltan = len(textos) - 1
    if faltan == 0:
        return []
    candidatas = pausas(audio, tasa)
    if len(candidatas) < faltan:
        return None
    total = len(audio) / tasa
    letras = np.cumsum([len(t) for t in textos], dtype=float)
    esperado = letras[:-1] / letras[-1] * total
    media = total / len(textos)
    nota = np.array(
        [[min(largo, 0.6) / 0.6 - 1.5 * abs(c - e) / media for c, largo in candidatas] for e in esperado], dtype=float
    )
    mejor = np.full(nota.shape, -np.inf)
    previo = np.zeros(nota.shape, dtype=int)
    mejor[0] = nota[0]
    for k in range(1, faltan):
        for j in range(k, len(candidatas)):
            p = int(np.argmax(mejor[k - 1][:j]))
            mejor[k][j] = mejor[k - 1][p] + nota[k][j]
            previo[k][j] = p
    j = int(np.argmax(mejor[-1]))
    puestos = [j]
    for k in range(faltan - 1, 0, -1):
        j = int(previo[k][j])
        puestos.append(j)
    puntos = [candidatas[j] for j in reversed(puestos)]
    bordes = [0.0, *(p for p, _ in puntos), total]
    for texto, desde, hasta in zip(textos, bordes, bordes[1:]):
        esperable = len(texto) / letras[-1] * total
        if not 0.4 * esperable - 0.3 <= hasta - desde <= 2.0 * esperable + 0.6:
            return None
    return puntos


def tono(audio: np.ndarray, tasa: int) -> tuple[float, float] | None:
    """Mediana y rango (del 10 al 90 %) del tono, en semitonos, por
    autocorrelacion. Solo sirve para comparar lecturas de una misma voz."""
    n, salto = int(0.04 * tasa), int(0.02 * tasa)
    corto, largo = int(tasa / 450), int(tasa / 70)
    piso = float(np.sqrt(np.mean(audio**2))) * 0.5
    notas = []
    for i in range(0, len(audio) - n - largo, salto):
        x = audio[i : i + n + largo]
        if float(np.sqrt(np.mean(x**2))) < piso:
            continue
        x = x - x.mean()
        f = np.fft.rfft(x, 4096)
        r = np.fft.irfft(np.abs(f) ** 2)
        if r[0] <= 0:
            continue
        k = corto + int(np.argmax(r[corto:largo]))
        if r[k] / r[0] > 0.45:
            notas.append(12 * np.log2(tasa / k / 55))
    if len(notas) < 10:
        return None
    return float(np.median(notas)), float(np.percentile(notas, 90) - np.percentile(notas, 10))


def elegir(medidas: list[tuple[float, float] | None]) -> int | None:
    """La lectura mas normal: la de tono mas cercano a la mediana, sin que sea
    de las planas."""
    validas = [(i, m) for i, m in enumerate(medidas) if m is not None]
    if not validas:
        return None
    centro = float(np.median([m[0] for _, m in validas]))
    rango = float(np.median([m[1] for _, m in validas]))
    return min(validas, key=lambda v: abs(v[1][0] - centro) + max(0.0, rango - v[1][1]))[0]


def huella(carpeta: Path) -> str:
    """Identifica la voz por su contenido: al volver a entrenarla cambia, y su
    ancla se hace de nuevo."""
    suma = hashlib.sha256()
    for nombre in ("ajuste.json", "voz.safetensors", "lora.safetensors"):
        archivo = carpeta / nombre
        if archivo.exists():
            suma.update(nombre.encode("ascii"))
            suma.update(archivo.read_bytes())
    return suma.hexdigest()[:16]
