"""Reserva entre procesos sin cargar CUDA."""

import os
import signal
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

LIB = Path(__file__).resolve().parents[1] / "lib"
sys.path.insert(0, str(LIB))
import reserva_gpu as gpu


class Reserva(unittest.TestCase):
    def test_titular_hijo_y_otro_proyecto(self):
        with tempfile.TemporaryDirectory() as d, patch.dict(os.environ, LOCALAPPDATA=d):
            marca = Path(d) / "ocupada"
            try:
                self.assertTrue(gpu.reservar(marca, lambda pid: True, lote=True))
                for hijo, esperado in [(False, "False"), (True, "True")]:
                    env = os.environ.copy()
                    if not hijo:
                        env.pop("READ_ALOUD_GPU_LOTE")
                    codigo = "import reserva_gpu as g,sys,pathlib;print(g.reservar(pathlib.Path(sys.argv[1]),lambda pid: True,lote=True))"
                    out = subprocess.check_output(
                        [sys.executable, "-B", "-c", codigo, str(marca if hijo else Path(d) / "otra")],
                        env=env,
                        cwd=LIB,
                        text=True,
                    )
                    self.assertEqual(out.strip(), esperado)
                marca.write_text("9999")
            finally:
                gpu.liberar()
            self.assertEqual(marca.read_text(), "9999")

    def lanzar(self, d, marca, espera):
        # Un paso pesado de mentira: reserva, dice si pudo y se queda un rato.
        codigo = (
            "import reserva_gpu as g,sys,pathlib,time;"
            "sys.path.insert(0,sys.argv[3]);import gpu;"
            "print(g.reservar(pathlib.Path(sys.argv[1]),gpu.vivo),gpu.os.getpid(),flush=True);time.sleep(float(sys.argv[2]))"
        )
        return subprocess.Popen(
            [
                sys.executable,
                "-B",
                "-c",
                codigo,
                str(marca),
                str(espera),
                str(LIB.parent / "voz_personalizada/proceso_qwen"),
            ],
            env={**os.environ, "LOCALAPPDATA": d},
            cwd=LIB,
            text=True,
            stdout=subprocess.PIPE,
        )

    @unittest.skipUnless(os.name == "nt", "gpu.vivo es de Windows")
    def test_dos_trabajos_a_la_vez_cancelacion_y_marca_obsoleta(self):
        with tempfile.TemporaryDirectory() as d:
            marcas = [Path(d) / "una", Path(d) / "otra"]
            pasos = [self.lanzar(d, m, 30) for m in marcas]
            try:
                # El numero lo da el propio paso: en un entorno virtual, el que
                # se abre es el lanzador y el que trabaja es su hijo.
                salidas = [p.stdout.readline().split() for p in pasos]
                pudo = [s[0] for s in salidas]
                self.assertEqual(sorted(pudo), ["False", "True"])
                gana = pudo.index("True")
                # El que gano dejo su numero, sin nada mas: es lo que lee el lector.
                self.assertEqual(marcas[gana].read_bytes(), salidas[gana][1].encode())
                self.assertFalse(marcas[1 - gana].exists())
                # Cancelado a la fuerza deja la marca, y otro puede empezar.
                os.kill(int(salidas[gana][1]), signal.SIGTERM)
                pasos[gana].wait()
                self.assertTrue(marcas[gana].exists())
                pasos.append(self.lanzar(d, marcas[gana], 0))
                self.assertEqual(pasos[-1].stdout.readline().split()[0], "True")
                pasos[-1].wait()
                self.assertFalse(marcas[gana].exists())
            finally:
                for p in pasos:
                    if p.poll() is None:
                        subprocess.run(["taskkill", "/PID", str(p.pid), "/T", "/F"], capture_output=True)
                    p.wait()
                    p.stdout.close()

    @unittest.skipUnless(os.name == "nt", "gpu.vivo es de Windows")
    def test_respeta_la_marca_antigua_de_un_proceso_vivo(self):
        with tempfile.TemporaryDirectory() as d:
            marca = Path(d) / "ocupada"
            marca.write_text(str(os.getpid()), encoding="ascii")
            p = self.lanzar(d, marca, 0)
            self.assertEqual(p.communicate()[0].split()[0], "False")
            self.assertEqual(marca.read_text(), str(os.getpid()))
