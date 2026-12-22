"""Vigilancia de la voz: reglas y servidor con dobles, sin cargar Qwen."""

from __future__ import annotations

import ast
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from types import SimpleNamespace as NS
from unittest.mock import Mock

import numpy as np

LIB = Path(__file__).resolve().parents[1] / "lib"
sys.path.insert(0, str(LIB))
import identidad_voz

TASA = 1000


def tono(segundos, nivel=0.5):
    return np.full(int(segundos * TASA), nivel, dtype=np.float32)


class Telemetria(unittest.TestCase):
    def test_se_apaga_antes_de_cargar_las_bibliotecas(self) -> None:
        for nombre in ("servidor_qwen.py", "crear_voz_qwen.py"):
            texto = (LIB / nombre).read_text(encoding="utf-8")
            apagada = texto.index('os.environ["ORT_DISABLE_TELEMETRY"] = "1"')
            self.assertLess(apagada, texto.index("qwen_tts import"), nombre)


class Reglas(unittest.TestCase):
    def test_ventanas_sin_silencio_y_hasta_el_final(self):
        audio = np.concatenate([np.zeros(500), tono(4.5), np.zeros(700)])
        trozos = identidad_voz.ventanas(audio, TASA)
        self.assertEqual([len(t) for t in trozos], [2000] * 4)
        self.assertTrue(all((t > 0).all() for t in trozos))
        self.assertEqual(identidad_voz.ventanas(tono(1.9), TASA), [])
        self.assertEqual(identidad_voz.ventanas(np.zeros(9000), TASA), [])

    def test_una_frase_corta_solo_se_mide_si_la_voz_lo_calibro(self):
        self.assertEqual([len(t) for t in identidad_voz.ventanas(tono(1.7), TASA, 1.5)], [1700])
        self.assertEqual(identidad_voz.ventanas(tono(1.4), TASA, 1.5), [])
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(identidad_voz.leer_minimo(Path(d)), 2.0)
            for valor, esperado in [(1.5, 1.5), (0.2, 2.0), (3, 2.0), ("x", 2.0), (None, 2.0)]:
                (Path(d) / "identidad.json").write_text(json.dumps({"minimo_s": valor}), encoding="utf-8")
                self.assertEqual(identidad_voz.leer_minimo(Path(d)), esperado)

    def test_agudos_de_una_toma_opaca(self):
        t = np.arange(48000) / 24000
        grave, agudo = np.sin(2 * np.pi * 500 * t), np.sin(2 * np.pi * 5000 * t)
        self.assertAlmostEqual(identidad_voz.agudos_db(grave + agudo, 24000), -3.0, 1)
        self.assertLess(identidad_voz.agudos_db(grave + 0.01 * agudo, 24000), -35)

    def test_la_peor_ventana_ve_un_cambio_al_final(self):
        audio = np.concatenate([tono(6, 0.9), tono(2, 0.3)])
        self.assertAlmostEqual(
            identidad_voz.peor_parecido(audio, TASA, lambda xs, t: [float(x.mean()) for x in xs]), 0.3, 5
        )
        self.assertIsNone(identidad_voz.peor_parecido(audio, TASA, lambda xs, t: [float("nan")] * len(xs)))

    def test_umbral_solo_si_es_valido(self):
        with tempfile.TemporaryDirectory() as d:
            archivo = Path(d) / "identidad.json"
            self.assertIsNone(identidad_voz.leer_umbral(Path(d)))
            casos = [({"umbral": 0.92, "ventana_s": 2.0}, 0.92), ({"umbral": 0.92, "ventana_s": 3.0}, None)]
            casos += [({"umbral": 1.2, "ventana_s": 2.0}, None), ({"ventana_s": 2.0}, None), ([], None)]
            for datos, esperado in casos:
                archivo.write_text(json.dumps(datos), encoding="utf-8")
                self.assertEqual(identidad_voz.leer_umbral(Path(d)), esperado)
            archivo.write_text("{", encoding="utf-8")
            self.assertIsNone(identidad_voz.leer_umbral(Path(d)))

    def test_repite_una_vez_y_con_tope(self):
        repetir = Mock(side_effect=[0.95, 0.5])
        dudosas, veces = identidad_voz.vigilar(
            list(range(5)), lambda i: 0.9, [0.99, 0.1, 0.2, 0.3, None].__getitem__, repetir
        )
        self.assertEqual((dudosas, veces), ([2, 3], 2))
        self.assertEqual([c.args[0] for c in repetir.call_args_list], [1, 2])
        medir = Mock()
        self.assertEqual(identidad_voz.vigilar([0], lambda i: None, medir, repetir), ([], 0))
        medir.assert_not_called()


class Servidor(unittest.TestCase):
    """vigilar_voz y medir_grupo, sacados del servidor. El "parecido" de un WAV
    es su primer valor."""

    def setUp(self):
        carpeta = tempfile.TemporaryDirectory()
        self.addCleanup(carpeta.cleanup)
        self.d = Path(carpeta.name)
        arbol = ast.parse((LIB / "servidor_qwen.py").read_text(encoding="utf-8"))
        nombres = {"vigilar_voz", "medir_grupo", "Cancelado"}
        partes = [n for n in arbol.body if getattr(n, "name", "") in nombres]
        self.tomas, self.cancelar = [], False
        self.e = {
            "Path": Path, "os": os, "time": time, "np": np, "identidad_voz": identidad_voz, "log": Mock(),
            "sf": NS(read=lambda p, dtype: (np.full(3 * TASA, float(Path(p).read_text()), dtype=np.float32), TASA)),
            "parecidos": lambda voces, clave, xs, t: [float(x[0]) for x in xs], "generar": self.generar,
            "turno_cancelado": lambda turno: self.cancelar, "opciones": NS(medir_identidad=False),
            "tiempos_cpu": Mock(), "uso_cpu": lambda *a: 0, "memoria_de_otros_gb": lambda: 0,
            "MuestraTarjeta": lambda: NS(terminar=lambda: None),
        }  # fmt: skip
        exec(compile(ast.Module(partes, []), "servidor", "exec", annotations.compiler_flag), self.e)
        self.voces = NS(umbrales={"a": 0.9}, minimos={}, defecto="a", sustituidas=set(), turno="")
        self.ordenes = [{"output_file": str(self.d / f"{i}.wav"), "bloque": 1, "turno": "t"} for i in range(3)]

    def generar(self, voces, ordenes):
        for orden in ordenes:
            Path(orden["output_file"]).write_text(str(self.tomas.pop(0)))
            self.ultima = orden
        return {"audio": 3, "repetidas": 0, "bloques": 1, "recortado": 0}

    def leer(self, i):
        return float(Path(self.ordenes[i]["output_file"]).read_text())

    def test_cambia_la_toma_mala_por_la_buena(self):
        self.tomas = [0.95, 0.5, 0.96, 0.97]
        r = self.e["medir_grupo"](self.voces, self.ordenes)
        self.assertEqual((r["voz_dudosa"], r["voz_sustituida"], r["repetidas"]), ([], [], 1))
        self.assertEqual(self.leer(1), 0.97)
        self.assertNotIn("bloque", self.ultima)
        self.assertEqual(len(list(self.d.iterdir())), 3)

    def test_si_sigue_mal_deja_la_mejor_y_no_se_guarda(self):
        self.tomas = [0.95, 0.6, 0.96, 0.4]
        r = self.e["medir_grupo"](self.voces, self.ordenes)
        self.assertEqual((r["voz_dudosa"], r["voz_sustituida"]), ([1], [1]))
        self.assertEqual(self.leer(1), 0.6)

    def test_sin_calibrar_no_mide(self):
        self.voces.umbrales, self.tomas = {}, [0.1, 0.1, 0.1]
        r = self.e["medir_grupo"](self.voces, self.ordenes)
        self.assertNotIn("voz_dudosa", r)
        self.assertEqual((r["voz_sustituida"], self.tomas), ([], []))

    def test_una_voz_sustituida_no_se_repite(self):
        self.tomas = [0.95, 0.1, 0.96]
        original = self.e["generar"]

        def generar(voces, ordenes):
            hecho = original(voces, ordenes)
            voces.sustituidas.add(self.ordenes[1]["output_file"])
            return hecho

        self.e["generar"] = generar
        r = self.e["medir_grupo"](self.voces, self.ordenes)
        self.assertEqual((r["voz_dudosa"], r["voz_sustituida"]), ([], [1]))

    def test_un_fallo_de_la_medida_no_quita_el_audio(self):
        self.tomas = [0.95, 0.5, 0.96]
        self.e["parecidos"] = Mock(side_effect=RuntimeError)
        r = self.e["medir_grupo"](self.voces, self.ordenes)
        self.assertEqual((r["voz_dudosa"], self.leer(1)), ([], 0.5))

    def test_cancelado_a_medias(self):
        self.tomas = [0.95, 0.5, 0.96]
        self.cancelar = True
        self.assertTrue(self.e["medir_grupo"](self.voces, self.ordenes)["cancelado"])


if __name__ == "__main__":
    unittest.main()
