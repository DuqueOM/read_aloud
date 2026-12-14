"""Crea una voz de Qwen3-TTS sin entrenar a partir de un audio de referencia.

Guarda en --salida la huella de la voz (voz.safetensors) y ajuste.json, lo que
lee lib\\servidor_qwen.py. No entrena nada: usa el mismo modelo base que la voz
propia, asi que no hay que bajar nada.

    <python de la voz> lib\\crear_voz_qwen.py --referencia frase.wav
        --salida <carpeta> --hf-home <cache> --idioma fr --nombre siwis

La referencia es de unos 10 a 30 s de una sola persona, sin musica ni ruido.
Solo hay que usar una voz propia o una que su licencia permita usar asi.
"""

import argparse
import atexit
import ctypes
import json
import os
import sys
from pathlib import Path

MODELO_BASE = "Qwen/Qwen3-TTS-12Hz-1.7B-Base"


def proceso_vivo(pid: int) -> bool:
    proceso = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
    if not proceso:
        return False
    codigo = ctypes.c_ulong()
    ctypes.windll.kernel32.GetExitCodeProcess(proceso, ctypes.byref(codigo))
    ctypes.windll.kernel32.CloseHandle(proceso)
    return codigo.value == 259  # STILL_ACTIVE


def marcar_tarjeta(archivo: str) -> bool:
    """Mientras exista, Read Aloud lee con Piper y la voz le deja la tarjeta
    grafica a este paso (lib\\servidor_qwen.py, --marca). False si otro paso
    vivo ya la tiene marcada."""
    if not archivo:
        return True
    marca = Path(archivo)
    try:
        if proceso_vivo(int(marca.read_text(encoding="ascii").strip())):
            return False
    except (OSError, ValueError):
        pass
    marca.write_text(str(os.getpid()), encoding="ascii")
    atexit.register(lambda: marca.unlink(missing_ok=True))
    return True


def main() -> int:
    argumentos = argparse.ArgumentParser(description=__doc__)
    argumentos.add_argument("--referencia", required=True, help="WAV con la voz a imitar")
    argumentos.add_argument("--salida", required=True, help="carpeta de la voz nueva")
    argumentos.add_argument("--hf-home", required=True, help="cache de Hugging Face con el modelo base")
    argumentos.add_argument("--idioma", required=True, help="codigo del idioma de la voz: es, en, fr...")
    argumentos.add_argument("--nombre", default="", help="como se muestra en Ajustes")
    argumentos.add_argument("--marca", default="", help="archivo que avisa que la tarjeta esta ocupada")
    argumentos.add_argument("--espera", type=float, default=12.0, help="segundos para que la voz abierta la suelte")
    opciones = argumentos.parse_args()

    referencia = Path(opciones.referencia)
    if not referencia.is_file():
        print(f"No existe la referencia: {referencia.name}", file=sys.stderr)
        return 1
    os.environ["HF_HOME"] = opciones.hf_home
    os.environ["HF_HUB_OFFLINE"] = "1"

    if not marcar_tarjeta(opciones.marca):
        print("La tarjeta grafica esta ocupada por otro paso.", file=sys.stderr)
        return 2

    import time

    import torch
    from huggingface_hub import snapshot_download
    from qwen_tts import Qwen3TTSModel
    from safetensors.torch import save_file

    # La voz abierta mira la marca cada 10 s: se le da tiempo de soltar la
    # tarjeta antes de cargar otra copia del modelo.
    if opciones.marca:
        time.sleep(opciones.espera)

    base = snapshot_download(MODELO_BASE, local_files_only=True)
    qwen = Qwen3TTSModel.from_pretrained(base, device_map="cuda:0", dtype=torch.bfloat16, attn_implementation="sdpa")
    huella = qwen.create_voice_clone_prompt(ref_audio=str(referencia), x_vector_only_mode=True)[0].ref_spk_embedding

    salida = Path(opciones.salida)
    salida.mkdir(parents=True, exist_ok=True)
    save_file({"voz": huella.detach().float().to("cpu").reshape(1, -1).contiguous()}, salida / "voz.safetensors")
    # Al final: una carpeta sin ajuste.json no cuenta como voz.
    ajuste = {"modelo_base": MODELO_BASE, "idioma": opciones.idioma, "nombre": opciones.nombre}
    (salida / "ajuste.json").write_text(json.dumps(ajuste, indent=1), encoding="utf-8")
    print(f"Voz creada en {salida.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
