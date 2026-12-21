"""Reserva entre procesos sin cargar CUDA."""

import os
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
