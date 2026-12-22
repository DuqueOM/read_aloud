"""Que cargar la voz propia no retenga la RAM del equipo (lib/servidor_qwen.py).

Solo la parte de Windows, sin modelo ni tarjeta: un archivo mapeado de 64 MB hace
de pesos. Corre con `python -m unittest discover -s tests`."""

import ast
import ctypes
import mmap
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path

SERVIDOR = Path(__file__).resolve().parents[1] / "lib" / "servidor_qwen.py"
MEGA = 1024 * 1024


def piezas() -> dict:
    arbol = ast.parse(SERVIDOR.read_text(encoding="utf-8"))
    arbol.body = [
        n
        for n in arbol.body
        if getattr(n, "name", "") in ("ram_disponible", "SinRetenerRam")
        or (isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "RAM_JUSTA")
    ]
    espacio = {"ctypes": ctypes, "threading": threading}
    exec(compile(arbol, str(SERVIDOR), "exec"), espacio)
    return espacio


def residente() -> int:
    class Memoria(ctypes.Structure):
        _fields_ = [("cb", ctypes.c_uint32), ("fallos", ctypes.c_uint32), ("pico", ctypes.c_size_t)] + [
            (n, ctypes.c_size_t) for n in ("actual", "a", "b", "c", "d", "e", "f")
        ]

    m = Memoria(cb=ctypes.sizeof(Memoria))
    ctypes.windll.kernel32.GetCurrentProcess.restype = ctypes.c_void_p
    ctypes.windll.psapi.GetProcessMemoryInfo(
        ctypes.c_void_p(ctypes.windll.kernel32.GetCurrentProcess()), ctypes.byref(m), m.cb
    )
    return m.actual


@unittest.skipUnless(sys.platform == "win32", "solo en Windows")
class CargaSinRetenerRam(unittest.TestCase):
    def leer(self, libre: int) -> tuple[int, int]:
        """Lo residente que suman 64 MB de pesos leidos, y su suma de control."""
        p = piezas()
        p["ram_disponible"] = lambda: libre
        with tempfile.TemporaryDirectory() as carpeta:
            archivo = Path(carpeta) / "pesos"
            archivo.write_bytes(bytes(range(256)) * (64 * MEGA // 256))
            with archivo.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as pesos:
                antes = residente()
                with p["SinRetenerRam"]():
                    suma = sum(pesos[i] for i in range(0, len(pesos), 4096 + 1))
                    time.sleep(0.6)
                    gasto = residente() - antes
                    # Lo devuelto se puede volver a leer, y es lo mismo.
                    self.assertEqual(suma, sum(pesos[i] for i in range(0, len(pesos), 4096 + 1)))
        return gasto, suma

    def test_con_poca_ram_devuelve_lo_leido(self):
        gasto, _ = self.leer(1024 * MEGA)
        self.assertLess(gasto, 16 * MEGA)

    def test_con_ram_de_sobra_no_toca_nada(self):
        gasto, _ = self.leer(8 * 1024 * MEGA)
        self.assertGreater(gasto, 48 * MEGA)

    def test_mide_la_ram_del_equipo(self):
        self.assertGreater(piezas()["ram_disponible"](), 0)

    def test_al_terminar_no_queda_ningun_hilo(self):
        antes = threading.active_count()
        with piezas()["SinRetenerRam"]():
            pass
        self.assertEqual(threading.active_count(), antes)

    def test_openblas_no_aparta_memoria_por_hilo(self):
        texto = SERVIDOR.read_text(encoding="utf-8")
        self.assertLess(texto.index('"OPENBLAS_NUM_THREADS"] = "1"'), texto.index("import numpy"))


if __name__ == "__main__":
    unittest.main()
