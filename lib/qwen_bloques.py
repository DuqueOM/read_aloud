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


# Solo convertir cantidades con unidad. Un teléfono o una etiqueta conserva sus grupos.
CANTIDAD = re.compile(
    r"(?<![\w.,:/+])(?<!\d[ \u00a0\u202f])([1-9][0-9]{0,2}(?:[ \u00a0\u202f][0-9]{3}){1,2})"
    r"(?=\s+(?:de\s+)?(pesos?|euros?|dólares?|dollars?|pounds?|personas|people|metros|meters|kilómetros|kilometers|kilogramos|kilograms|centímetros|centimeters|km|kg|km/h|USD|MXN|EUR)\b)",
    re.IGNORECASE,
)


def cantidad(m: re.Match, idioma: str) -> str:
    valor = int("".join(m[1].split()))
    millones, resto = divmod(valor, 1_000_000)
    partes = []
    if millones:
        if idioma == "en":
            partes.append(en_palabras(millones, idioma) + " million")
        elif millones == 1:
            partes.append("un millón")
        else:
            prefijo = re.sub("veintiuno$", "veintiún", en_palabras(millones, idioma))
            partes.append(re.sub("uno$", "un", prefijo) + " millones")
        if idioma == "es" and not resto and not re.match(r"\s+de\b", m.string[m.end() :], re.I):
            partes.append("de")
    if resto:
        palabra = en_palabras(resto, idioma)
        if idioma == "es":
            femenino = m[2].lower() == "personas"
            palabra = re.sub("veintiuno$", "veintiuna" if femenino else "veintiún", palabra)
            palabra = re.sub("uno$", "una" if femenino else "un", palabra)
            if femenino:
                palabra = re.sub(r"cientos(?= (?!.*\bmil\b)|$)", "cientas", palabra)
        partes.append(palabra)
    return " ".join(partes)


# Solo con contexto explicito. No inferir telefonos a partir de importes.
TELEFONO = re.compile(
    r"(\b(?:llama al|llame al|tel[e\u00e9]fono|celular|call|phone(?: number)?|mobile)\b:?[ \t]+)"
    r"(\+?[0-9](?:[ \t\u00a0\u202f-]?[0-9]){6,14})(?!\w|[ \t\u00a0\u202f-][0-9]|[.,:/][0-9])"
    r"(?!\s+(?:personas|people|pesos|euros|dollars|USD|MXN|EUR)\b)",
    re.I,
)
# Leer el par completo antes de interpretar signos sueltos. Un guion
# pegado solo al segundo valor ("5% -10%") conserva su signo negativo.
_VALOR_PCT = r"([+\-\u2212]?)(0|[1-9][0-9]{0,5})(?:[.,]([0-9]{1,6}))?[ \u00a0\u202f]*%"
_SEPARADOR_PCT = (
    r"([ \u00a0\u202f]*[+/\u2212\u2010-\u2014][ \u00a0\u202f]*"
    r"|-[ \u00a0\u202f]*|[ \u00a0\u202f]+-[ \u00a0\u202f]+)"
)
_SEGUNDO_PCT = re.compile(_SEPARADOR_PCT + _VALOR_PCT)
PORCENTAJE = re.compile(
    r"(?<!\d[ \u00a0\u202f])(?<![\w%.,:+/\-\u2212])" + _VALOR_PCT + r"((?:" + _SEGUNDO_PCT.pattern + r")*)(?!\w)"
)
VERSION = re.compile(r"(\bversi[o\u00f3]n\s+)([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3})(?![\w-]|\.\d)", re.I)


# Exigir separadores distintos, dos decimales y moneda explícita.
IMPORTE_ES = re.compile(
    r"(?<![\w.,:/+\-\u2212])(?<!\d[ \u00a0\u202f])([+\-\u2212]?)"
    r"([1-9][0-9]{0,2})([.,])([0-9]{3})(?!\3)[.,]([0-9]{2})"
    r"[ \u00a0\u202f]+(euros|pesos)\b",
    re.I,
)


# Solo cantidades con unidad expresa y dos grupos de miles inequívocos.
# No confundir el signo matemático menos con un intervalo.
_GRUPO_MIL = r"[1-9][0-9]{0,2}[ \u00a0\u202f][0-9]{3}"
_GUION = r"[ \u00a0\u202f]*[-\u2010-\u2014][ \u00a0\u202f]*"
RANGO_MILES = re.compile(
    rf"(?<![\w.,:/+\-\u2212\u2010-\u2014])(?<!\d[ \u00a0\u202f])({_GRUPO_MIL}){_GUION}({_GRUPO_MIL})"
    r"(?=[ \u00a0\u202f]+(?:pesos|euros|dólares|dollars|pounds|USD|MXN|EUR|metros|meters|kilómetros|kilometers|kilogramos|kilograms|centímetros|centimeters|km|kg)\b)",
    re.I,
)
# Los dos importes deben usar la misma moneda y los mismos separadores.
RANGO_CENTAVOS = re.compile(
    r"(?<![\w.,:/+\-\u2212\u2010-\u2014])(?<!\d[ \u00a0\u202f])"
    r"(?P<inicio>[1-9][0-9]{0,2}(?P<mil>[.,])[0-9]{3}(?!(?P=mil))(?P<dec>[.,])[0-9]{2}"
    r"[ \u00a0\u202f]+(?P<moneda>euros|pesos))"
    + _GUION
    + r"(?P<fin>[1-9][0-9]{0,2}(?P=mil)[0-9]{3}(?P=dec)[0-9]{2}[ \u00a0\u202f]+(?P=moneda))\b",
    re.I,
)


def importe_es(m: re.Match) -> str:
    def masculino(n: int) -> str:
        return re.sub("uno$", "un", re.sub("veintiuno$", "veintiún", en_palabras(n, "es")))

    signo = "más " if m[1] == "+" else "menos " if m[1] else ""
    entero = masculino(int(m[2] + m[4]))
    moneda = m[6].lower()
    unidad = "céntimo" if moneda == "euros" else "centavo"
    resto = int(m[5])
    return f"{signo}{entero} {moneda} y {masculino(resto)} {unidad}{'' if resto == 1 else 's'}"


def cifras(texto: str, idioma: str) -> str:
    return " ".join(UNIDADES[idioma][int(c)] for c in texto if c.isdigit())


def porcentaje(m: re.Match, idioma: str) -> str:
    # No expandir medio intervalo si una cifra puede indicar millares.
    es = idioma == "es"
    signos = {"+": "más" if es else "plus", "-": "menos" if es else "minus", "−": "menos" if es else "minus"}

    def valor(signo: str, entero: str, decimal: str | None) -> str:
        parte = en_palabras(int(entero), idioma)
        if decimal:
            parte += (" coma " if es else " point ") + cifras(decimal, idioma)
        return (signos[signo] + " " if signo else "") + parte + (" por ciento" if es else " percent")

    def ambiguo(entero: str, decimal: str | None) -> bool:
        return entero != "0" and decimal is not None and len(decimal) == 3

    signo, entero, decimal, resto = m[1], m[2], m[3], m[4]
    if ambiguo(entero, decimal):
        return m[0]
    primero = valor(signo, entero, decimal)
    if not resto:
        return primero
    # Una barra o una cadena de tres valores no especifica un intervalo simple.
    segundo = _SEGUNDO_PCT.fullmatch(resto)
    if not segundo:
        return m[0]
    separador, signo, entero, decimal = segundo.groups()
    operador = separador.strip()
    if operador == "/" or ambiguo(entero, decimal):
        return m[0]
    enlace = signos[operador] if operador in ("+", "−") else ("a" if es else "to")
    return f"{primero} {enlace} {valor(signo, entero, decimal)}"


def para_decir(texto: str, idioma: str) -> str:
    """El texto, con los numeros que la voz confunde escritos en palabras.

    "0027, Perfiles" salia "Top 27", "D 27" o un balbuceo, y "27, Perfiles"
    a veces sin el numero. Solo se expanden los formatos identificados
    y los idiomas medidos."""
    if idioma not in UNIDADES:
        return texto

    def ceros(m: re.Match) -> str:
        cifras = m.group()
        if len(cifras) == 3 and re.search(r"\d[ \u00a0\u202f]$", m.string[: m.start()]):
            return cifras
        resto = cifras.lstrip("0")
        dichos = [UNIDADES[idioma][0]] * (len(cifras) - len(resto))
        if len(resto) > 6:
            dichos += [UNIDADES[idioma][int(c)] for c in resto]
        elif resto:
            dichos.append(en_palabras(int(resto), idioma))
        return " ".join(dichos)

    def telefono(m: re.Match) -> str:
        prefijo = ("m\u00e1s " if idioma == "es" else "plus ") if m[2].startswith("+") else ""
        # En la escucha, seis ceros seguidos se redujeron a cinco incluso
        # con comas. Dar la cuenta evita que se pierda una cifra al repetir.
        digitos = re.sub(r"[^0-9]", "", m[2])
        grupos = []
        for parte in re.split(r"(0{4,})", digitos):
            if not parte:
                continue
            if len(parte) >= 4 and not parte.strip("0"):
                grupos.append(en_palabras(len(parte), idioma) + (" ceros" if idioma == "es" else " zeros"))
            else:
                grupos.extend(cifras(parte[i : i + 2], idioma) for i in range(0, len(parte), 2))
        return m[1] + prefijo + ", ".join(grupos)

    def version(m: re.Match) -> str:
        separador = " punto " if idioma == "es" else " point "
        return m[1] + separador.join(
            cifras(c, idioma) if c.startswith("0") else en_palabras(int(c), idioma) for c in m[2].split(".")
        )

    def rango_miles(m: re.Match) -> str:
        inicio = en_palabras(int("".join(m[1].split())), idioma)
        return inicio + (" a " if idioma == "es" else " to ") + m[2]

    texto = RANGO_MILES.sub(rango_miles, texto)
    if idioma == "es":
        texto = RANGO_CENTAVOS.sub(r"\g<inicio> a \g<fin>", texto)
        texto = IMPORTE_ES.sub(importe_es, texto)
    texto = TELEFONO.sub(telefono, texto)
    texto = PORCENTAJE.sub(lambda m: porcentaje(m, idioma), texto)
    texto = VERSION.sub(version, texto)
    texto = CANTIDAD.sub(lambda m: cantidad(m, idioma), texto)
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
        # En frases de varias palabras, descontar 300 ms puede aceptar
        # la pausa de la primera sílaba como fin de toda la frase.
        margen = 0.3 if len(texto.split()) < 3 else 0.0
        if not 0.4 * esperable - margen <= hasta - desde <= 2.0 * esperable + 0.6:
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
            with archivo.open("rb") as origen:
                while bloque := origen.read(1024 * 1024):
                    suma.update(bloque)
    return suma.hexdigest()[:16]
