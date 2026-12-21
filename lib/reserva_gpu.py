"""Reserva por usuario de la primera GPU CUDA. La marca de texto sigue siendo compatible."""

import atexit
import json
import os
import secrets
import tempfile
import threading
from pathlib import Path

_guardia = threading.RLock()
_archivo = None
_marca = None
_variable = "READ_ALOUD_GPU_LOTE"


def liberar():
    global _archivo, _marca
    with _guardia:
        if _archivo is None:
            return
        try:
            if _marca and _marca.read_text(encoding="ascii").strip() == str(os.getpid()):
                _marca.unlink()
        except OSError:
            pass
        finally:
            _archivo.close()
            _archivo = _marca = None
            os.environ.pop(_variable, None)


def reservar(marca, vivo, lote=False):
    global _archivo, _marca
    with _guardia:
        if _archivo is not None:
            return _marca == marca
        carpeta = Path(os.environ.get("LOCALAPPDATA") or tempfile.gettempdir()) / "Read Aloud"
        carpeta.mkdir(parents=True, exist_ok=True)
        ruta = carpeta / "cuda0.lock"
        ruta.touch(exist_ok=True)
        archivo = ruta.open("r+b")
        try:
            try:
                if os.name == "nt":
                    import msvcrt

                    msvcrt.locking(archivo.fileno(), msvcrt.LK_NBLCK, 1)
                else:
                    import fcntl

                    fcntl.flock(archivo, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                # Unicamente el proceso hijo del lote que conserva esta reserva.
                if not lote or not os.getenv(_variable):
                    return False
                try:
                    archivo.seek(1)
                    datos = json.loads(archivo.read())
                    return (
                        datos["token"] == os.getenv(_variable)
                        and datos["marca"] == str(marca)
                        and vivo(datos["pid"])
                        and int(marca.read_text()) == datos["pid"]
                    )
                except (OSError, ValueError, KeyError):
                    return False
            if marca and marca.exists():
                try:
                    if vivo(int(marca.read_text(encoding="ascii").strip())):
                        return False
                except ValueError:
                    pass
            token = secrets.token_hex(16)
            archivo.seek(1)
            archivo.write(json.dumps({"token": token, "pid": os.getpid(), "marca": str(marca)}).encode())
            archivo.truncate()
            archivo.flush()
            if marca:
                marca.write_text(str(os.getpid()), encoding="ascii")
            _archivo, _marca = archivo, marca
            if lote:
                os.environ[_variable] = token
            atexit.register(liberar)
            return True
        finally:
            if archivo is not _archivo:
                archivo.close()
