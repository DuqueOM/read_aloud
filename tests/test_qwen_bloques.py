"""Pruebas de lib/qwen_bloques.py: no cargan el modelo ni usan la tarjeta.

python -m unittest discover -s tests
"""

from itertools import product
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parents[1] / "lib"))
import qwen_bloques as qb

TASA = 24000


def voz(segundos: float, nota: float = 120.0) -> np.ndarray:
    t = np.arange(int(segundos * TASA)) / TASA
    return 0.2 * sum(np.sin(2 * np.pi * nota * k * t) / k for k in range(1, 6)).astype(np.float32)


def callado(segundos: float) -> np.ndarray:
    return np.zeros(int(segundos * TASA), dtype=np.float32)


class ParaDecir(unittest.TestCase):
    def test_intervalos_de_porcentajes(self):
        # Al combinar dos porcentajes, ninguna cifra ni signo se pierde.
        for lang, left, right, sep, space in product(
            ("es", "en"),
            ("0%", "-2%", "+3.15%", "10%", "99,05%", "100%"),
            ("1%", "-1%", "+1%", "0,05%", "100%"),
            ("-", "‐", "‑", "–", "—", "+", "−"),
            ("", " ", "\u00a0", "\u202f"),
        ):
            enlace = {"+": ("más", "plus"), "−": ("menos", "minus")}.get(sep, ("a", "to"))
            texto = left.replace("%", space + "%") + space + sep + space + right.replace("%", space + "%")
            with self.subTest(texto=texto, idioma=lang):
                esperado = " ".join((qb.para_decir(left, lang), enlace[lang == "en"], qb.para_decir(right, lang)))
                self.assertEqual(qb.para_decir(texto, lang), esperado)

    def test_signos_y_limites_de_porcentajes(self):
        for texto, es, en in (
            ("5%-10%", "cinco por ciento a diez por ciento", "five percent to ten percent"),
            ("5%+10%", "cinco por ciento más diez por ciento", "five percent plus ten percent"),
            ("5%−10%", "cinco por ciento menos diez por ciento", "five percent minus ten percent"),
            ("-5%--2%", "menos cinco por ciento a menos dos por ciento", "minus five percent to minus two percent"),
            ("-5%–+2%", "menos cinco por ciento a más dos por ciento", "minus five percent to plus two percent"),
            ("0,5%-1.25%", "cero coma cinco por ciento a uno coma dos cinco por ciento",
             "zero point five percent to one point two five percent"),
            ("5% y 10%", "cinco por ciento y diez por ciento", "five percent y ten percent"),
            ("-10%", "menos diez por ciento", "minus ten percent"),
            ("5% (-10%)", "cinco por ciento (menos diez por ciento)", "five percent (minus ten percent)"),
            ("5% -10%", "cinco por ciento menos diez por ciento", "five percent minus ten percent"),
        ):
            for lang, expected in (("es", es), ("en", en)):
                with self.subTest(texto=texto, lang=lang):
                    self.assertEqual(qb.para_decir(f"({texto}).", lang), f"({expected}).")
            self.assertEqual(qb.para_decir(texto, "fr"), texto)

    def test_no_adivinar_porcentajes_ambiguos(self):
        for texto in ("10-20%", "5%10%", "5%2", "5%abc", "5%20archivo", "1.234%-2%", "5%-1,234%", "5%2F10%", "5%/10%", "5%-10%-15%", "5% – 10% – 15%"):
            for lang in ("es", "en"):
                with self.subTest(texto=texto, lang=lang):
                    self.assertEqual(qb.para_decir(texto, lang), texto)

    def test_intervalos_monetarios(self):
        for raya in ("-", "–", "—", "‑", " - "):
            for espacio in (" ", "\u00a0", "\u202f"):
                numeros = f"10{espacio}000{raya}20{espacio}000"
                self.assertEqual(qb.para_decir(numeros + " pesos", "es"), "diez mil a veinte mil pesos")
                self.assertEqual(qb.para_decir(numeros + " dollars", "en"), "ten thousand to twenty thousand dollars")
            t = f"1.500,20 euros{raya}2.500,30 euros"
            self.assertEqual(
                qb.para_decir(t, "es"),
                "mil quinientos euros y veinte céntimos a dos mil quinientos euros y treinta céntimos",
            )
            self.assertEqual(qb.para_decir(t, "en"), t)
        self.assertEqual(qb.para_decir("21 000-31 000 pesos", "es"), "veintiún mil a treinta y un mil pesos")
        self.assertEqual(qb.para_decir("10 001-20 001 pesos", "es"), "diez mil uno a veinte mil un pesos")

    def test_rangos_con_unidades_expandidas(self):
        for unidad in ("metros", "kilómetros", "kilogramos", "centímetros", "km", "kg"):
            self.assertEqual(qb.para_decir(f"10 000-20 000 {unidad}", "es"), f"diez mil a veinte mil {unidad}")
        self.assertEqual(qb.para_decir("10 000-20 000 meters", "en"), "ten thousand to twenty thousand meters")

    def test_no_convertir_operaciones_en_intervalos_monetarios(self):
        for texto in ("10 000-20 000", "10 000 - 20 000 = -10 000", "2026-12-19", "1.10.2-1.10.3", "12:45-13:00"):
            for idioma in ("es", "en"):
                self.assertEqual(qb.para_decir(texto, idioma), texto)
        for texto in ("1.500,20 euros-2.500,30 pesos", "10 000−20 000 pesos", "10 000-20 000-30 000 pesos"):
            self.assertNotIn(" a ", qb.para_decir(texto, "es"))

    def test_cantidades_con_unidad(self):
        for espacio in (" ", "\u00a0", "\u202f"):
            self.assertEqual(qb.para_decir(f"21{espacio}000 pesos.", "es"), "veintiún mil pesos.")
            self.assertEqual(qb.para_decir(f"21{espacio}000 dollars.", "en"), "twenty-one thousand dollars.")
        self.assertEqual(qb.para_decir("1 000 000 de pesos", "es"), "un millón de pesos")
        self.assertEqual(qb.para_decir("1 000 000 dollars", "en"), "one million dollars")
        self.assertEqual(qb.para_decir("12 005 personas", "es"), "doce mil cinco personas")
        self.assertEqual(qb.para_decir("31 021 euros", "es"), "treinta y un mil veintiún euros")

    def test_importes_con_dos_separadores(self):
        for texto, dicho in (
            ("1.234,56 euros", "mil doscientos treinta y cuatro euros y cincuenta y seis céntimos"),
            ("1,234.56 pesos", "mil doscientos treinta y cuatro pesos y cincuenta y seis centavos"),
            ("−1.021,01 euros", "menos mil veintiún euros y un céntimo"),
            ("+31,001.00 pesos", "más treinta y un mil un pesos y cero centavos"),
        ):
            self.assertEqual(qb.para_decir(texto, "es"), dicho)
            self.assertEqual(qb.para_decir(texto, "en"), texto)
        for texto in ("1.234.56 euros", "1,234 pesos", "1.234,56", "1.234.567,89 euros",
                      "1,234.567 pesos", "1 234,56 pesos", "v1.234,56 euros"):
            self.assertEqual(qb.para_decir(texto, "es"), texto)

    def test_no_unir_identificadores(self):
        for texto in ("Referencia 21 345.", "Tel. 55 1234 5678", "1.10.2", "12:34", "21 123 pesos"):
            self.assertEqual(qb.para_decir(texto, "fr"), texto)
        self.assertNotIn("mil", qb.para_decir("Código 21 000", "es"))
        self.assertEqual(qb.para_decir("21 123,45 pesos", "es"), "21 123,45 pesos")

    def test_ceros_delante_en_palabras(self):
        for texto, idioma, dicho in (
            ("0027, Perfiles de personalidad.", "es", "cero cero veintisiete, Perfiles de personalidad."),
            ("El ADR 0019 y el ADR-0021.", "es", "El ADR cero cero diecinueve y el ADR-cero cero veintiuno."),
            ("El agente 007.", "es", "El agente cero cero siete."),
            ("0027, Voice profiles.", "en", "zero zero twenty-seven, Voice profiles."),
            ("Código 01234567.", "es", "Código cero uno dos tres cuatro cinco seis siete."),
            ("000.", "es", "cero cero cero."),
        ):
            self.assertEqual(qb.para_decir(texto, idioma), dicho)

    def test_el_numero_que_abre_la_frase(self):
        self.assertEqual(qb.para_decir("27, Perfiles.", "es"), "veintisiete, Perfiles.")
        self.assertEqual(qb.para_decir("3. Problemas.", "es"), "tres. Problemas.")
        self.assertEqual(qb.para_decir("(12) Anexo.", "en"), "(twelve) Anexo.")

    def test_numeros_con_contexto(self):
        for text, lang, expected in (
            ("Llame al 55 0000 0027.", "es", "Llame al cinco cinco, seis ceros, dos siete."),
            ("Call 55 0000 0027.", "en", "Call five five, six zeros, two seven."),
            ("Call 55 1234 0287.", "en", "Call five five, one two, three four, zero two, eight seven."),
            ("Llame al 55 1234 0287.", "es", "Llame al cinco cinco, uno dos, tres cuatro, cero dos, ocho siete."),
            ("Call +1-555-1234.", "en", "Call plus one five, five five, one two, three four."),
            ("La tasa es de -0,05%.", "es", "La tasa es de menos cero coma cero cinco por ciento."),
            ("Rate -0.05 %.", "en", "Rate minus zero point zero five percent."),
            ("Version 1.10.02", "en", "Version one point ten point zero two"),
            ("Versi\u00f3n 1.10.2.", "es", "Versi\u00f3n uno punto diez punto dos."),
        ):
            self.assertEqual(qb.para_decir(text, lang), expected)
        for text in ("1.234%", "1.10.2", "Version 1.2.3.4", "Call 1234567890123456", "21 000", "21 000%", "v1.2.3"):
            self.assertEqual(qb.para_decir(text, "en"), text)

    def test_lo_demas_queda_igual(self):
        for texto in (
            "15 minutos de audio.",
            "0,05 puntos y 0.5 más.",
            "1.250 euros.",
            "1.10.1, versión nueva.",
            "La cita es a las 08:05 del 05/12/2026.",
            "El 2026-05-04 llamó al 555-0123.",
            "El color 00ff00 y 0x1F.",
            "0 errores.",
            "Había 27, como siempre.",
        ):
            self.assertEqual(qb.para_decir(texto, "es"), texto)
        self.assertEqual(qb.para_decir("0027, Profils.", "fr"), "0027, Profils.")

    def test_numeros(self):
        for n, es, en in (
            (0, "cero", "zero"),
            (21, "veintiuno", "twenty-one"),
            (40, "cuarenta", "forty"),
            (99, "noventa y nueve", "ninety-nine"),
            (100, "cien", "one hundred"),
            (516, "quinientos dieciséis", "five hundred sixteen"),
            (1027, "mil veintisiete", "one thousand twenty-seven"),
            (21001, "veintiún mil uno", "twenty-one thousand one"),
            (31000, "treinta y un mil", "thirty-one thousand"),
            (
                999999,
                "novecientos noventa y nueve mil novecientos noventa y nueve",
                "nine hundred ninety-nine thousand nine hundred ninety-nine",
            ),
        ):
            self.assertEqual((qb.en_palabras(n, "es"), qb.en_palabras(n, "en")), (es, en))


class Juntar(unittest.TestCase):
    def test_une_las_seguidas_del_mismo_bloque(self):
        ordenes = [{"bloque": b, "voz": "a", "lang": "es"} for b in (0, 0, 1, 1, 2)]
        self.assertEqual(qb.juntar(ordenes), [[0, 1], [2, 3], [4]])

    def test_otro_idioma_empieza_otro_bloque(self):
        self.assertEqual(qb.juntar([{"bloque": 0, "lang": "es"}, {"bloque": 0, "lang": "en"}]), [[0], [1]])


class Cortes(unittest.TestCase):
    def test_una_frase_no_se_corta(self):
        self.assertEqual(qb.cortes(voz(2), TASA, ["hola"]), [])

    def test_corta_en_la_pausa_entre_frases(self):
        audio = np.concatenate([voz(2), callado(0.4), voz(3)])
        ((punto, largo),) = qb.cortes(audio, TASA, ["a" * 30, "b" * 45])
        self.assertAlmostEqual(punto, 2.2, delta=0.05)
        self.assertAlmostEqual(largo, 0.4, delta=0.05)

    def test_no_confunde_la_pausa_de_una_coma(self):
        # Una coma a los 1.2 s y el punto a los 3.6: el corte va en el punto.
        audio = np.concatenate([voz(1.2), callado(0.2), voz(2.2), callado(0.4), voz(2)])
        ((punto, _),) = qb.cortes(audio, TASA, ["a" * 55, "b" * 32])
        self.assertAlmostEqual(punto, 3.8, delta=0.05)

    def test_tres_frases_en_orden(self):
        audio = np.concatenate([voz(2), callado(0.3), voz(1.5), callado(0.3), voz(2.5)])
        puntos = qb.cortes(audio, TASA, ["a" * 30, "b" * 22, "c" * 37])
        self.assertEqual(len(puntos), 2)
        self.assertAlmostEqual(puntos[0][0], 2.15, delta=0.05)
        self.assertAlmostEqual(puntos[1][0], 3.95, delta=0.05)

    def test_sin_pausas_para_todas_no_corta(self):
        self.assertIsNone(qb.cortes(voz(5), TASA, ["a" * 30, "b" * 45]))

    def test_no_partir_report_por_una_pausa_temprana(self):
        audio = np.concatenate([voz(0.22), callado(0.08), voz(2.93)])
        textos = ["The report is ready.", "The budget is twenty-one thousand dollars."]
        self.assertIsNone(qb.cortes(audio, TASA, textos))
        # Una palabra realmente corta puede tener esa duración.
        self.assertIsNotNone(qb.cortes(audio, TASA, ["OK.", textos[1]]))

    def test_una_frase_imposible_no_se_acepta(self):
        # La unica pausa deja dos palabras largas en tres segundos y pico.
        audio = np.concatenate([voz(0.5), callado(0.3), voz(7)])
        self.assertIsNone(qb.cortes(audio, TASA, ["a" * 90, "b" * 30]))


class Ancla(unittest.TestCase):
    def test_mide_el_tono(self):
        centro, rango = qb.tono(voz(1, 220), TASA)
        self.assertAlmostEqual(centro, 24, delta=0.3)
        self.assertLess(rango, 0.5)

    def test_sin_voz_no_hay_tono(self):
        self.assertIsNone(qb.tono(callado(1), TASA))

    def test_elige_la_mas_normal_y_no_la_plana(self):
        self.assertEqual(qb.elegir([(20, 6), (24, 6), (20.2, 2), (19, 6), None]), 0)
        self.assertIsNone(qb.elegir([None, None]))

    def test_la_huella_cambia_con_la_voz(self):
        with tempfile.TemporaryDirectory() as carpeta:
            c = Path(carpeta)
            (c / "voz.safetensors").write_bytes(b"1")
            antes = qb.huella(c)
            self.assertEqual(antes, qb.huella(c))
            (c / "voz.safetensors").write_bytes(b"2")
            self.assertNotEqual(antes, qb.huella(c))


if __name__ == "__main__":
    unittest.main()
