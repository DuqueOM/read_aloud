"""Contrato de diagnóstico sin iniciar el servidor ni importar Qwen."""
from __future__ import annotations

import ast
import os
import tempfile
import time
import unittest
from pathlib import Path
from types import SimpleNamespace as NS
from unittest.mock import Mock

source = Path(__file__).resolve().parents[3] / "lib" / "servidor_qwen.py"
tree = ast.parse(source.read_text(encoding="utf-8-sig"))
definitions = [n for n in tree.body if isinstance(n, ast.FunctionDef)
               and n.name in {"medir_identidad", "medir_grupo", "voz_del_bloque", "guardar_ancla"}]
for node in tree.body:
    if isinstance(node, ast.ClassDef) and node.name == "Voces":
        definitions.extend(n for n in node.body if isinstance(n, ast.FunctionDef)
                           and n.name in {"de_la_orden", "ancla"})
    if isinstance(node, ast.ClassDef) and node.name == "Cancelado":
        definitions.append(node)
exec(compile(ast.Module(definitions, type_ignores=[]), str(source), "exec"))

qwen_bloques = NS(FRASES_ANCLA={"es": ["texto"]})
BLOQUES_MALOS = 3
log = Mock()
tiempos_cpu = memoria_de_otros_gb = Mock(return_value=0)
uso_cpu = Mock(return_value=0)
MuestraTarjeta = lambda: NS(terminar=lambda: None)
turno_cancelado = Mock(return_value=False)
opciones = NS(medir_identidad=False)
sf = NS(read=Mock())
torch = NS(nn=NS(functional=NS(cosine_similarity=Mock(return_value=0.87654))))


class Mono(list):
    ndim = 1


def vector(norm=1):
    v = Mock(shape=(2,), device="cpu")
    for method in (v.detach, v.float, v.flatten, v.to):
        method.return_value = v
    v.norm.return_value = norm
    return v


def generar(voces, ordenes):
    for orden in ordenes:
        de_la_orden(voces, orden)
    return dict(audio=3, repetidas=0, bloques=1, recortado=0)


class Ancla(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        opciones.anclas = directory.name
        self.path = Path(directory.name) / "prueba_es.pt"
        self.path.write_bytes(b"anterior")
        self.v = NS(malos=0, anclas={}, sin_ancla=set(), huellas={"a": "prueba"}, _ficha=Mock(return_value="lista"))
        torch.is_tensor = Mock(return_value=True)
        self.codes = NS(ndim=2, numel=lambda: 40)

    def test_fallo_de_escritura(self):
        def interrupted(data, path):
            path.write_bytes(b"parcial")
            raise OSError
        torch.save = interrupted
        with self.assertRaises(OSError):
            guardar_ancla(self.path, self.codes, "texto")
        self.assertEqual(self.path.read_bytes(), b"anterior")
        self.assertEqual(list(self.path.parent.iterdir()), [self.path])

    def test_sustitucion_completa(self):
        torch.save = lambda data, path: path.write_bytes(b"nueva")
        guardar_ancla(self.path, self.codes, "texto")
        self.assertEqual(self.path.read_bytes(), b"nueva")
        self.assertEqual(list(self.path.parent.iterdir()), [self.path])

    def test_ancla_invalida(self):
        for entry in ({}, {"codigos": self.codes, "texto": "otro idioma"},
                      {"codigos": NS(ndim=1), "texto": "texto"},
                      {"codigos": NS(ndim=2, numel=lambda: 0), "texto": "texto"}):
            self.v.anclas.clear()
            self.v.sin_ancla.clear()
            torch.load = Mock(return_value=entry)
            self.assertIsNone(ancla(self.v, "a", "es"))
            self.assertEqual(self.v.sin_ancla, {("a", "es")})
        self.v._ficha.assert_not_called()

    def test_una_carga(self):
        torch.load = Mock(return_value={"codigos": self.codes, "texto": "texto"})
        for _ in range(2):
            self.assertEqual(ancla(self.v, "a", "es"), "lista")
        torch.load.assert_called_once_with(self.path, map_location="cpu", weights_only=True)


class Identidad(unittest.TestCase):
    def setUp(self):
        self.modelo = NS(tts_model_type="custom", config=NS(tts_model_type="original"))
        self.prompt = Mock(return_value=[NS(ref_spk_embedding=vector())])
        self.v = NS(modelo=self.modelo, qwen=NS(create_voice_clone_prompt=self.prompt),
                    defecto="a", vectores={"a": vector()}, umbrales={}, sustituidas=set(), turno="",
                    agregar=Mock(side_effect=FileNotFoundError))
        self.orders = [dict(output_file="uno"), dict(output_file="dos", voz="ausente")]
        sf.read = Mock(return_value=(Mono(range(8)), 4))
        opciones.medir_identidad = False
        turno_cancelado.return_value = False

    def test_sustitucion_por_intento(self):
        self.assertEqual(medir_grupo(self.v, self.orders)["voz_sustituida"], [1])
        del self.orders[1]["voz"]
        self.assertEqual(medir_grupo(self.v, self.orders)["voz_sustituida"], [])
        sf.read.assert_not_called()

    def test_todas_las_frases_del_bloque(self):
        self.v.de_la_orden = lambda orden: de_la_orden(self.v, orden)
        orders = self.orders + [dict(output_file="tres", voz="ausente")]
        self.assertEqual(voz_del_bloque(self.v, orders, [1, 2]), "a")
        self.assertEqual(self.v.sustituidas, {"dos", "tres"})
        self.v.agregar.assert_called_once()

    def test_optativo(self):
        opciones.medir_identidad = True
        result = medir_grupo(self.v, self.orders)
        self.assertEqual(result["similitud_voz"], [0.8765, None])
        self.assertGreaterEqual(result["identidad_ms"], 0)
        sf.read.assert_called_once_with("uno", dtype="float32")
        self.assertTrue(self.prompt.call_args.kwargs["x_vector_only_mode"])

    def test_fallo_restaura_configuracion(self):
        self.prompt.side_effect = ValueError()
        self.assertEqual(medir_identidad(self.v, self.orders), [None, None])
        self.assertEqual(self.modelo.tts_model_type, "custom")
        self.assertEqual(self.modelo.config.tts_model_type, "original")

    def test_corto_o_sin_referencia(self):
        sf.read.return_value = Mono(range(7)), 4
        self.assertEqual(medir_identidad(self.v, self.orders), [None, None])
        self.prompt.assert_not_called()

    def test_vector_nulo(self):
        self.v.vectores["a"] = vector(0)
        self.assertEqual(medir_identidad(self.v, self.orders), [None, None])

    def test_cancelacion_antes_de_leer(self):
        opciones.medir_identidad = True
        turno_cancelado.return_value = True
        self.assertTrue(medir_grupo(self.v, self.orders)["cancelado"])
        sf.read.assert_not_called()


if __name__ == "__main__":
    unittest.main()
