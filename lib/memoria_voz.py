"""La RAM mientras se carga Qwen3-TTS: la comparten servidor_qwen.py y crear_voz_qwen.py."""

import ctypes
import threading

RAM_JUSTA = 3 * 1024**3  # con menos libre, la carga devuelve lo que ya copio


def ram_disponible() -> int:
    class Estado(ctypes.Structure):
        _fields_ = [("largo", ctypes.c_uint32), ("uso", ctypes.c_uint32)] + [
            (n, ctypes.c_uint64) for n in ("total", "libre", "p_total", "p_libre", "v_total", "v_libre", "extra")
        ]

    estado = Estado(largo=ctypes.sizeof(Estado))
    return estado.libre if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(estado)) else RAM_JUSTA


class SinRetenerRam:
    """Mientras se prepara la voz, devuelve a Windows la RAM que ya no usa.

    Los pesos se leen con el archivo mapeado en memoria: van a la tarjeta, pero
    lo ya copiado sigue contando como RAM en uso por unos segundos, y grabar los
    grafos deja despues 1 GB que casi no se vuelve a tocar. Con poca RAM libre,
    Windows se la quitaria a los demas programas. Lo que haga falta vuelve solo."""

    def __enter__(self):
        self._fin = threading.Event()
        self._hilo = threading.Thread(target=self._soltar, daemon=True)
        self._hilo.start()
        return self

    def __exit__(self, *_):
        self._fin.set()
        self._hilo.join(2)

    def _soltar(self) -> None:
        proceso = ctypes.windll.kernel32.GetCurrentProcess
        proceso.restype = ctypes.c_void_p
        while not self._fin.wait(0.25):
            try:
                if ram_disponible() < RAM_JUSTA:
                    ctypes.windll.psapi.EmptyWorkingSet(ctypes.c_void_p(proceso()))
            except (AttributeError, OSError):
                return
