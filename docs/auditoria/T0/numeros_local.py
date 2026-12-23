"""Pruebas de números y agrupación sin importar el motor de audio ni NumPy."""
import ast
import sys
import tempfile
import types
import unittest
from pathlib import Path


def deny_external(event, args):
    if event.startswith(("socket.", "subprocess.", "os.system", "ctypes.dlopen")):
        raise PermissionError(event)


def load_text_module(root=None):
    sys.addaudithook(deny_external)
    root = Path(root).resolve(strict=True) if root is not None else Path(__file__).resolve().parents[3]
    path = root / "lib/qwen_bloques.py"
    tree = ast.parse(path.read_text(encoding="utf-8-sig"))
    tree.body = [n for n in tree.body if not (
        isinstance(n, ast.Import) and n.names[0].name == "numpy"
    )]
    module = types.ModuleType("qwen_bloques")
    exec(compile(tree, str(path), "exec"), module.__dict__)
    return module


def main():
    module = load_text_module()
    root = Path(__file__).resolve().parents[3]
    path = root / "tests/test_qwen_bloques.py"
    tree = ast.parse(path.read_text(encoding="utf-8-sig"))
    tree.body = [n for n in tree.body if (
        isinstance(n, ast.ClassDef) and n.name in ("ParaDecir", "Juntar")
    ) or (isinstance(n, ast.ImportFrom) and n.module == "itertools")]
    original = ast.parse(path.read_text(encoding="utf-8-sig"))
    anchor = next(n for n in original.body if isinstance(n, ast.ClassDef) and n.name == "Ancla")
    anchor.body = [n for n in anchor.body if getattr(n, "name", "") == "test_la_huella_cambia_con_la_voz"]
    if not anchor.body:
        raise RuntimeError("Falta el control de huella")
    tree.body.append(anchor)
    suite = unittest.TestSuite()
    env = {"Path": Path, "tempfile": tempfile, "qb": module, "unittest": unittest, "__name__": "__main__"}
    exec(compile(tree, str(path), "exec"), env)
    for name in ("ParaDecir", "Juntar", "Ancla"):
        suite.addTests(unittest.defaultTestLoader.loadTestsFromTestCase(env[name]))
    return not unittest.TextTestRunner().run(suite).wasSuccessful()


if __name__ == "__main__":
    sys.exit(main())
