"""Mide el umbral de identidad de una voz, en el procesador y sin GPU.

Solo carga el codificador de hablante del modelo base. Lee WAV locales, no los
modifica y no muestra rutas ni textos. Escribe `identidad.json` donde se le diga;
copiarlo a la carpeta de la voz activa la vigilancia (lib/identidad_voz.py).

Uso: identidad_calibrar.py modelo.safetensors voz.safetensors identidad.json \
         --propia "patron" ... --ajena "patron" ... [--maximo 120]

Las propias deben traer emociones, idiomas y textos distintos, y las ajenas,
voces parecidas en tono. Se elige con la mitad y se comprueba con la otra.
"""

import argparse
import glob
import json
import sys
import time
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
from qwen_tts.core.models.configuration_qwen3_tts import Qwen3TTSSpeakerEncoderConfig
from qwen_tts.core.models.modeling_qwen3_tts import Qwen3TTSSpeakerEncoder, mel_spectrogram
from safetensors import safe_open
from safetensors.torch import load_file
from scipy.signal import resample_poly

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib"))
import identidad_voz

TASA = 24000
opciones = argparse.ArgumentParser()
opciones.add_argument("base")
opciones.add_argument("voz")
opciones.add_argument("salida", type=Path)
opciones.add_argument("--propia", nargs="+", required=True)
opciones.add_argument("--ajena", nargs="+", required=True)
opciones.add_argument("--maximo", type=int, default=120, help="audios por patron")
o = opciones.parse_args()

torch.set_num_threads(4)
torch.manual_seed(1)
codificador = Qwen3TTSSpeakerEncoder(Qwen3TTSSpeakerEncoderConfig(enc_dim=2048, sample_rate=TASA)).eval()
with safe_open(o.base, "pt") as f:
    prefijo = "speaker_encoder."
    codificador.load_state_dict(
        {k.removeprefix(prefijo): f.get_tensor(k).float() for k in f.keys() if k.startswith(prefijo)}
    )
referencia = load_file(o.voz)["voz"][0].float()


@torch.inference_mode()
def parecidos(trozos: list[np.ndarray], tasa: int) -> list[float]:
    mel = mel_spectrogram(
        torch.from_numpy(np.stack(trozos).astype(np.float32)),
        n_fft=1024,
        num_mels=128,
        sampling_rate=tasa,
        hop_size=256,
        win_size=1024,
        fmin=0,
        fmax=12000,
    ).transpose(1, 2)
    return torch.nn.functional.cosine_similarity(codificador(mel).float(), referencia[None], dim=1).tolist()


def medir(patrones: list[str], corte: float = 0) -> np.ndarray:
    """La peor ventana de cada audio o, con corte, un trozo al azar de esos segundos."""
    valores, azar = [], np.random.default_rng(1)
    for patron in patrones:
        archivos = sorted(glob.glob(patron))
        for archivo in azar.permutation(archivos)[: o.maximo]:
            audio, tasa = sf.read(archivo, dtype="float32")
            audio = audio.mean(1) if audio.ndim > 1 else audio
            audio = resample_poly(audio, TASA, tasa) if tasa != TASA else audio
            if corte:
                sobra = len(audio) - int(corte * TASA)
                if sobra < 0:
                    continue
                desde = int(azar.integers(0, sobra + 1))
                audio = audio[desde : desde + int(corte * TASA)]
            # Al quitar el silencio de los extremos, un trozo puede quedar mas corto.
            valor = identidad_voz.peor_parecido(audio, TASA, parecidos, corte * 0.8 or identidad_voz.VENTANA_S)
            if valor is not None:
                valores.append(valor)
    return azar.permutation(np.array(valores))


inicio = time.perf_counter()
propias, ajenas = medir(o.propia), medir(o.ajena)
if len(propias) < 60 or len(ajenas) < 60:
    sys.exit(f"Faltan audios de dos segundos o mas: {len(propias)} propios y {len(ajenas)} ajenos (minimo 60)")
a, b = propias[::2], ajenas[::2]
bajo, alto = float(np.percentile(a, 1)), float(b.max())
print(
    f"{len(propias)} propios y {len(ajenas)} ajenos en {time.perf_counter() - inicio:.0f} s. Propios p1 {bajo:.4f}, ajenos max {alto:.4f}"
)
if bajo <= alto:
    sys.exit("Las voces se solapan: no hay un umbral fiable. No se escribe nada.")
umbral = round((bajo + alto) / 2, 4)
falsas, coladas = float((propias[1::2] < umbral).mean()), float((ajenas[1::2] >= umbral).mean())
print(f"umbral {umbral}. Con la otra mitad: {falsas:.2%} de falsas alarmas y {coladas:.2%} de ajenas sin ver")
if falsas > 0.02 or coladas > 0.05:
    sys.exit("No se confirma con la otra mitad. No se escribe nada.")
# Frases mas cortas que la ventana: solo si el mismo umbral tambien sirve.
minimo = identidad_voz.VENTANA_S
cortas, otras = medir(o.propia, identidad_voz.MINIMO_S), medir(o.ajena, identidad_voz.MINIMO_S)
if min(len(cortas), len(otras)) >= 60:
    f, c = float((cortas < umbral).mean()), float((otras >= umbral).mean())
    if f <= 0.02 and c <= 0.05:
        minimo = identidad_voz.MINIMO_S
    print(
        f"trozos de {identidad_voz.MINIMO_S} s ({len(cortas)} y {len(otras)}): {f:.2%} de falsas alarmas y {c:.2%} sin ver; se mide desde {minimo} s"
    )
o.salida.write_text(
    json.dumps(
        {
            "umbral": umbral,
            "ventana_s": identidad_voz.VENTANA_S,
            "minimo_s": minimo,
            "propios": len(propias),
            "ajenos": len(ajenas),
            "falsas_alarmas": falsas,
            "ajenas_sin_ver": coladas,
        },
        indent=1,
    ),
    encoding="utf-8",
)
