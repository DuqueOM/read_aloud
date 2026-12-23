"""Crea una voz de Qwen3-TTS sin entrenar a partir de un audio de referencia.

Guarda en --salida la huella de la voz (voz.safetensors) y ajuste.json, lo que
lee lib\\servidor_qwen.py. No entrena nada: usa el mismo modelo base que la voz
propia.

    <python de la voz> lib\\crear_voz_qwen.py --referencia frase.wav
        --salida <carpeta> --hf-home <cache> --idioma fr --nombre siwis

La referencia es de unos 10 a 30 s de una sola persona, sin musica ni ruido.
Solo hay que usar una voz propia o una que su licencia permita usar asi.

Con --hablante, la referencia la dice antes una de las voces ya hechas de
Qwen3-TTS CustomVoice (si esta bajado) a partir de --texto-archivo; despues se
lee con el modelo base, como las demas: los dos modelos no caben a la vez.
"""

import argparse
import reserva_gpu
import ctypes
import json
import os
import sys
from pathlib import Path

from memoria_voz import SinRetenerRam

MODELO_BASE = "Qwen/Qwen3-TTS-12Hz-1.7B-Base"
MODELO_HABLANTES = "Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice"
IDIOMAS = {"es": "Spanish", "en": "English", "fr": "French", "de": "German", "it": "Italian", "pt": "Portuguese"}


def proceso_vivo(pid: int) -> bool:
    proceso = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
    if not proceso:
        return False
    codigo = ctypes.c_ulong()
    ctypes.windll.kernel32.GetExitCodeProcess(proceso, ctypes.byref(codigo))
    ctypes.windll.kernel32.CloseHandle(proceso)
    return codigo.value == 259  # STILL_ACTIVE


def marcar_tarjeta(archivo: str) -> bool:
    """Mientras exista, Yomika-Voice lee con Piper y la voz le deja la tarjeta
    grafica a este paso (lib\\servidor_qwen.py, --marca). False si otro paso
    vivo ya la tiene marcada."""
    return reserva_gpu.reservar(Path(archivo) if archivo else None, proceso_vivo)


def main() -> int:
    argumentos = argparse.ArgumentParser(description=__doc__)
    origen = argumentos.add_mutually_exclusive_group(required=True)
    origen.add_argument("--referencia", help="WAV con la voz a imitar")
    origen.add_argument("--hablante", help="voz de CustomVoice que dice la referencia: serena, ryan...")
    argumentos.add_argument("--texto-archivo", default="", help="con --hablante, el texto que dice (UTF-8)")
    argumentos.add_argument("--salida", required=True, help="carpeta de la voz nueva")
    argumentos.add_argument("--hf-home", required=True, help="cache de Hugging Face con el modelo base")
    argumentos.add_argument("--idioma", required=True, help="codigo del idioma de la voz: es, en, fr...")
    argumentos.add_argument("--nombre", default="", help="como se muestra en Ajustes")
    argumentos.add_argument(
        "--modelo", default=MODELO_BASE, help="modelo base: el de Yomika-Voice o la carpeta de otro"
    )
    argumentos.add_argument("--marca", default="", help="archivo que avisa que la tarjeta esta ocupada")
    argumentos.add_argument("--espera", type=float, default=12.0, help="segundos para que la voz abierta la suelte")
    opciones = argumentos.parse_args()

    # Antes de que nada importe numpy: OpenBLAS aparta memoria por cada hilo del
    # procesador, y aqui el trabajo va en la tarjeta.
    os.environ["OPENBLAS_NUM_THREADS"] = "1"
    salida = Path(opciones.salida)
    if opciones.referencia:
        referencia = Path(opciones.referencia)
        if not referencia.is_file():
            print(f"No existe la referencia: {referencia.name}", file=sys.stderr)
            return 1
        import soundfile as sf

        try:
            duracion = sf.info(str(referencia)).duration
        except RuntimeError:
            print("No puedo leer ese audio: usa un WAV, FLAC, MP3 u OGG.", file=sys.stderr)
            return 1
        if duracion < 5:
            print("La grabacion es muy corta: hacen falta al menos 5 segundos (mejor de 10 a 30).", file=sys.stderr)
            return 1
    else:
        referencia = salida / "referencia.wav"
        texto = Path(opciones.texto_archivo)
        if opciones.idioma not in IDIOMAS or not texto.is_file():
            print("Con --hablante hacen falta --texto-archivo y un idioma que Qwen3-TTS hable.", file=sys.stderr)
            return 1
    os.environ["HF_HOME"] = opciones.hf_home
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["ORT_DISABLE_TELEMETRY"] = "1"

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

    def cargar(modelo: str):
        carpeta = modelo if Path(modelo).is_dir() else snapshot_download(modelo, local_files_only=True)
        with SinRetenerRam():
            return Qwen3TTSModel.from_pretrained(
                carpeta, device_map="cuda:0", dtype=torch.bfloat16, attn_implementation="sdpa"
            )

    salida.mkdir(parents=True, exist_ok=True)
    if opciones.hablante:
        import soundfile as sf

        hablantes = cargar(MODELO_HABLANTES)
        torch.manual_seed(1234)
        audios, tasa = hablantes.generate_custom_voice(
            text=Path(opciones.texto_archivo).read_text(encoding="utf-8-sig").strip(),
            speaker=opciones.hablante,
            language=IDIOMAS[opciones.idioma],
        )
        sf.write(referencia, audios[0], tasa)
        del hablantes
        torch.cuda.empty_cache()

    qwen = cargar(opciones.modelo)
    # Leer la referencia gasta mas RAM que cargar el modelo.
    with SinRetenerRam():
        huella = qwen.create_voice_clone_prompt(ref_audio=str(referencia), x_vector_only_mode=True)[0].ref_spk_embedding

    save_file({"voz": huella.detach().float().to("cpu").reshape(1, -1).contiguous()}, salida / "voz.safetensors")
    # Al final: una carpeta sin ajuste.json no cuenta como voz.
    ajuste = {"modelo_base": opciones.modelo, "idioma": opciones.idioma, "nombre": opciones.nombre}
    (salida / "ajuste.json").write_text(json.dumps(ajuste, indent=1), encoding="utf-8")
    print(f"Voz creada en {salida.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
