"""Proceso residente de Qwen3-TTS para Read Aloud, con una voz afinada.

Habla el mismo protocolo que Piper con --json-input, para que el proceso
residente lo trate igual: lee una orden por linea en la entrada y escribe la
ruta del WAV cuando termina. Una linea puede traer tambien una lista de
ordenes; entonces se generan juntas, que en la tarjeta grafica cuesta casi lo
mismo que una sola, y se escribe una ruta por orden, en el mismo orden.

    {"text": "Hola.", "output_file": "C:\\...\\ra_1_0000.wav", "lang": "es", "grupo": "1-0",
     "voz": "C:\\...\\voz_app"}

"grupo" es opcional: el nombre con que Read Aloud anota ese grupo en su
registro de eventos. A la primera ruta de cada grupo se le agregan, tras un
tabulador, las medidas del grupo en JSON (cuanto tardo, el audio que salio, la
carga del procesador y de la tarjeta). Piper no las da; Read Aloud acepta las
dos formas.

Una voz es una carpeta con ajuste.json y voz.safetensors (su huella). La
entrenada trae ademas las capas LoRA de la epoca elegida, en
lora.safetensors; una voz sin entrenar (lib\\crear_voz_qwen.py) no. --voz es
la voz con que arranca; cada orden puede pedir otra con "voz" (la carpeta),
si usa el mismo modelo base. El modelo base se toma de la cache de Hugging
Face que se indique.

El modelo ocupa unos 5 GB de memoria de video. El proceso se queda abierto,
para que ninguna lectura espere a que cargue, hasta que otro programa
necesite la tarjeta grafica o pasen --inactivo minutos sin ordenes (0 es
nunca). Entonces termina y la libera. Read Aloud lo vuelve a abrir en cuanto
la tarjeta queda libre, o con la siguiente lectura si termino por --inactivo.

Todo lo que no es el protocolo (avisos de las librerias, errores) va a
--registro: si llegara a la salida, Read Aloud lo leeria como una ruta.
"""

import argparse
import atexit
import ctypes
import json
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

# La salida del protocolo se separa antes de importar nada: algunas librerias
# escriben avisos en la salida estandar al cargarse.
protocolo = os.fdopen(os.dup(sys.stdout.fileno()), "w", encoding="utf-8", buffering=1)

argumentos = argparse.ArgumentParser()
argumentos.add_argument("--voz", required=True, help="carpeta de la voz con que arranca")
argumentos.add_argument("--hf-home", required=True, help="cache de Hugging Face con el modelo base")
argumentos.add_argument("--registro", required=True)
argumentos.add_argument("--silencio", type=float, default=0.36, help="segundos de silencio al final")
# El tope de 0.3 s se eligio de oido (26 de noviembre de 2026) entre 0.6, 0.45
# y 0.3, con ocho frases en espanol e ingles de la voz propia.
argumentos.add_argument(
    "--pausa-maxima",
    type=float,
    default=0.3,
    help="segundos que puede durar, como mucho, un silencio dentro de la frase; 0 los deja como salen",
)
argumentos.add_argument("--inactivo", type=float, default=0.0, help="minutos sin ordenes antes de terminar; 0 es nunca")
argumentos.add_argument("--lote", type=int, default=4, help="frases que Read Aloud puede mandar juntas")
argumentos.add_argument("--marca", default="", help="archivo que otro paso deja mientras usa la tarjeta grafica")
argumentos.add_argument(
    "--listo", default="", help="archivo que se crea cuando el modelo ya esta cargado y se borra al terminar"
)
argumentos.add_argument("--clave", default="", help="lo que se escribe en --listo, para saber de que proceso es")
argumentos.add_argument(
    "--reserva",
    default="",
    help="archivo donde Read Aloud anota 'pid MiB' de su traductor en la tarjeta, que no cuenta como otro programa",
)
argumentos.add_argument(
    "--anclas",
    default="",
    help="carpeta donde se guarda el ancla de cada voz; sin ella no se lee por bloques",
)
argumentos.add_argument("--cancelar", default="", help="archivo con el `turno` del grupo que ya no hace falta")
argumentos.add_argument(
    "--latido", default="", help="archivo cuya fecha cambia mientras se genera: el lector no lo toma por colgado"
)
argumentos.add_argument(
    "--prueba", default="", help="lee una frase con --voz, la guarda en este WAV y termina: 0 si la voz sirve"
)
argumentos.add_argument("--medir-identidad", action="store_true", help="diagnóstico local de similitud por WAV")
opciones = argumentos.parse_args()

registro = open(opciones.registro, "a", encoding="utf-8", buffering=1)
os.dup2(registro.fileno(), sys.stdout.fileno())
os.dup2(registro.fileno(), sys.stderr.fileno())
sys.stdout = sys.stderr = registro
os.environ["HF_HOME"] = opciones.hf_home
os.environ["HF_HUB_OFFLINE"] = "1"
# ONNX Runtime (lo importa qwen_tts) puede traer su telemetria encendida.
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
# OpenBLAS (numpy y scipy traen uno cada uno) aparta memoria por cada hilo del
# procesador: con 24, 1,5 GB comprometidos. Aqui el trabajo va en la tarjeta.
os.environ["OPENBLAS_NUM_THREADS"] = "1"

import numpy as np
import soundfile as sf
import torch
from huggingface_hub import snapshot_download
from peft import LoraConfig, inject_adapter_in_model, set_peft_model_state_dict
from peft.tuners.lora import LoraLayer
from qwen_tts import Qwen3TTSModel
from qwen_tts.core.models.modeling_qwen3_tts import mel_spectrogram
from qwen_tts.inference.qwen3_tts_model import VoiceClonePromptItem
from safetensors.torch import load_file

sys.path.insert(0, str(Path(__file__).parent))
import crear_voz_qwen
import identidad_voz
import qwen_bloques
import qwen_rapido

# Cada voz ocupa un hueco de la tabla de voces del modelo, desde ID_VOZ (el de
# la receta oficial); su nombre es solo la etiqueta con que se pide al generar.
ID_VOZ = 3000
MAX_VOCES = 12
# Si tantos bloques seguidos salen mal, este proceso sigue frase por frase: cada
# uno que falla cuesta generarlo dos veces.
BLOQUES_MALOS = 4
MAX_BLOQUES = 3  # los que Read Aloud manda juntos (Get-VoiceBlocks)
IDIOMAS = {"es": "Spanish", "en": "English", "fr": "French", "de": "German", "it": "Italian", "pt": "Portuguese"}
NIVEL_DB = -19.0  # el de las voces de Piper que usa Read Aloud
PICO_DB = -1.0
UMBRAL_SILENCIO_DB = -45.0
MARGEN_S = 0.05
# Al acortar un silencio interno, las dos partes se funden en este tiempo para
# que el corte no haga clic.
FUNDIDO_S = 0.005
# Una frase que dura mucho mas o mucho menos de lo esperable por su largo es
# casi siempre un fallo del muestreo (repite, se queda muda o corta): se
# repite una vez. 12.5 codigos por segundo.
SEGUNDOS_POR_LETRA = 0.065
CODIGOS_POR_SEGUNDO = 12.5


# Cargar el modelo tarda unos 20 s (16 desde que las librerias estan
# importadas), y hasta un minuto si el disco no las tiene en la cache; esa
# espera se nota al pedir una lectura.
# Por eso el proceso se queda abierto mientras nadie mas necesite la tarjeta:
# cada REVISION_S mira cuanta memoria usan los demas programas, y si despues
# de un rato sin leer usan CEDER_SI_OTROS_GB mas que al cargar (o que lo menos
# que se les haya visto usar despues), termina y se la deja. La lectura siguiente lo vuelve a abrir. Se compara con lo que
# habia al cargar, y no con cero, porque Windows y el navegador siempre
# ocupan algo, y porque en Windows la memoria que informa CUDA no coincide
# exactamente con la de nvidia-smi; las diferencias, en cambio, si.
REVISION_S = 10
QUIETO_ANTES_DE_CEDER_S = 60
CEDER_SI_OTROS_GB = 1.5
# Con que codigo termina, para que Read Aloud sepa si volver a abrirlo cuando
# la tarjeta quede libre (si cedio) o esperar a la siguiente lectura (si fue
# por --inactivo).
SALIDA_ENTRADA_CERRADA = 0
SALIDA_INACTIVO = 3
SALIDA_MARCA = 4
SALIDA_OTRO_PROGRAMA = 5


def proceso_vivo(pid: int) -> bool:
    if pid <= 0:
        return False
    if sys.platform == "linux":
        # Solo se admiten marcas del mismo espacio de PID. No usar marcas
        # del anfitrion en contenedores con identificadores independientes.
        try:
            state = (Path("/proc") / str(pid) / "stat").read_text(encoding="utf-8", errors="replace")
            return state.rsplit(") ", 1)[1].split()[0] not in {"Z", "X", "x"}
        except (OSError, IndexError):
            return False
    proceso = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
    if not proceso:
        return False
    codigo = ctypes.c_ulong()
    ctypes.windll.kernel32.GetExitCodeProcess(proceso, ctypes.byref(codigo))
    ctypes.windll.kernel32.CloseHandle(proceso)
    return codigo.value == 259  # STILL_ACTIVE


def tarjeta_pedida() -> bool:
    """Si un paso pesado de la carpeta de trabajo dejo su marca (scripts/gpu.py)
    y ese proceso sigue vivo. Entonces Read Aloud lee con Piper y este proceso
    termina para dejarle la tarjeta entera."""
    if not opciones.marca or not os.path.exists(opciones.marca):
        return False
    try:
        pid = int(Path(opciones.marca).read_text(encoding="ascii").strip())
    except (OSError, ValueError):
        return False
    return proceso_vivo(pid)


def memoria_del_traductor_gb() -> float:
    """Lo que ocupa en la tarjeta el traductor de Read Aloud (ADR 0016), si
    esta abierto a la vez: no es otro programa, y sin descontarlo la voz
    cederia la tarjeta por error."""
    if not opciones.reserva or not os.path.exists(opciones.reserva):
        return 0.0
    try:
        pid, mib = Path(opciones.reserva).read_text(encoding="ascii").split()
        if not proceso_vivo(int(pid)):
            return 0.0
        return float(mib) * 2**20 / 1e9
    except (OSError, ValueError):
        return 0.0


def memoria_de_otros_gb() -> float:
    libre, total = torch.cuda.mem_get_info()
    return (total - libre - torch.cuda.memory_reserved()) / 1e9 - memoria_del_traductor_gb()


# Medidas de cada grupo para el registro de eventos de Read Aloud: con ellas se
# ve despues si un grupo lento coincidio con el procesador ocupado, con otro
# programa en la tarjeta o con la tarjeta a pocos MHz (un portatil con bateria
# o en modo de ahorro).


class _Filetime(ctypes.Structure):
    _fields_ = [("bajo", ctypes.c_uint32), ("alto", ctypes.c_uint32)]


def tiempos_cpu() -> tuple[int, int] | None:
    """(inactivo, total) del procesador desde que arranco Windows, sumando
    todos los nucleos, en unidades de 100 ns."""
    if sys.platform != "win32":
        # /proc/stat puede incluir nucleos ajenos al contenedor.
        # No atribuir al lector una medicion de otra maquina.
        return None
    inactivo, nucleo, usuario = _Filetime(), _Filetime(), _Filetime()
    if not ctypes.windll.kernel32.GetSystemTimes(ctypes.byref(inactivo), ctypes.byref(nucleo), ctypes.byref(usuario)):
        return None

    def valor(f: _Filetime) -> int:
        return (f.alto << 32) | f.bajo

    # El tiempo del nucleo ya incluye el inactivo.
    return valor(inactivo), valor(nucleo) + valor(usuario)


def uso_cpu(antes: tuple[int, int] | None, despues: tuple[int, int] | None) -> float | None:
    """Porcentaje del procesador ocupado entre dos lecturas de tiempos_cpu."""
    if not antes or not despues:
        return None
    total = despues[1] - antes[1]
    if total <= 0:
        return None
    return round(100 * (1 - (despues[0] - antes[0]) / total), 1)


NVIDIA_SMI = shutil.which("nvidia-smi")
CAMPOS_TARJETA = ["uso_pct", "temp_c", "mhz", "w", "pstate"]


def leer_tarjeta() -> dict | None:
    """Uso, temperatura, reloj, consumo y estado de energia de la tarjeta, de
    nvidia-smi. Tarda unos 100 ms: se llama desde otro hilo."""
    if not NVIDIA_SMI:
        return None
    try:
        salida = subprocess.run(
            [
                NVIDIA_SMI,
                "--query-gpu=utilization.gpu,temperature.gpu,clocks.sm,power.draw,pstate",
                "--format=csv,noheader,nounits",
            ],
            capture_output=True,
            text=True,
            timeout=3,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    lineas = salida.strip().splitlines()
    if not lineas:
        return None
    datos = {}
    for campo, valor in zip(CAMPOS_TARJETA, (v.strip() for v in lineas[0].split(","))):
        if campo == "pstate":
            datos[campo] = valor
            continue
        try:
            datos[campo] = float(valor)
        except ValueError:
            datos[campo] = None
    return datos


class MuestraTarjeta:
    """Lee la tarjeta una vez, un poco despues de empezar el grupo, cuando ya
    esta generando; sin frenar la generacion."""

    RETRASO_S = 0.8

    def __init__(self) -> None:
        self.datos: dict | None = None
        self._hilo = threading.Thread(target=self._medir, daemon=True)
        self._listo = threading.Event()
        self._hilo.start()

    def _medir(self) -> None:
        if not self._listo.wait(self.RETRASO_S):
            self.datos = leer_tarjeta()

    def terminar(self) -> dict | None:
        # Un grupo que termino antes de la muestra no espera por ella.
        self._listo.set()
        self._hilo.join(timeout=0.3)
        return self.datos


def log(mensaje: str) -> None:
    print(time.strftime("%Y-%m-%d %H:%M:%S"), mensaje, flush=True)


def sacar_capas_lora(modulo: torch.nn.Module) -> list:
    """Quita las capas LoRA, deja la capa original en su lugar y devuelve
    (capa, A, B, escala) de cada una, con A y B en el procesador."""
    capas = []
    for nombre, hijo in list(modulo.named_children()):
        if isinstance(hijo, LoraLayer):
            a = hijo.lora_A["default"].weight.detach().to("cpu")
            b = hijo.lora_B["default"].weight.detach().to("cpu")
            setattr(modulo, nombre, hijo.base_layer)
            capas.append((hijo.base_layer, a, b, float(hijo.scaling["default"])))
        else:
            capas += sacar_capas_lora(hijo)
    return capas


def diferencia(capa, a, b, escala) -> torch.Tensor:
    """Lo que la voz entrenada suma a los pesos de una capa."""
    destino = capa.weight.device
    return escala * (b.to(destino).float() @ a.to(destino).float())


class Cancelado(Exception):
    """Read Aloud ya no necesita el grupo que se esta generando."""


TASA_HABLANTE = 24000  # la del codificador de hablante


def turno_cancelado(turno: str) -> bool:
    """Si --cancelar nombra este grupo. Cada grupo lleva un turno que no se
    repite: lo que quede escrito de otro no cuenta."""
    if not turno or not opciones.cancelar:
        return False
    try:
        return Path(opciones.cancelar).read_text(encoding="ascii").strip() == turno
    except (OSError, ValueError):
        return False


ultimo_latido = 0.0


def latir() -> None:
    """Marca que se sigue generando, una vez por segundo como mucho."""
    global ultimo_latido
    ahora = time.monotonic()
    if not opciones.latido or ahora - ultimo_latido < 1:
        return
    ultimo_latido = ahora
    try:
        Path(opciones.latido).touch()
    except OSError:
        pass


def guardar_ancla(archivo: Path, codigos, texto: str) -> None:
    """Una escritura truncada nunca reemplaza la referencia anterior."""
    with tempfile.NamedTemporaryFile(dir=archivo.parent, suffix=".part", delete=False) as temporal:
        ruta = Path(temporal.name)
    try:
        torch.save({"codigos": codigos, "texto": texto}, ruta)
        ruta.replace(archivo)
    finally:
        ruta.unlink(missing_ok=True)


class Voces:
    """Las voces cargadas en el modelo, cada una en su hueco.

    Las capas LoRA de una voz entrenada se funden en los pesos, que hace cada
    paso una multiplicacion en vez de tres. Redondea a bf16, pero la
    prediccion casi no cambia: se midio una divergencia KL media de 0.002 en
    la primera prediccion de 10 frases, con el mismo codigo mas probable en
    todas. Para leer con una voz sin entrenar hay que quitarlas: la primera
    vez se guarda una copia de los pesos originales en la memoria del equipo."""

    def __init__(self, qwen, base: str) -> None:
        self.qwen = qwen
        self.modelo = qwen.model
        self.base = base
        self.por_carpeta: dict[str, tuple[str, str]] = {}  # carpeta -> (nombre, clave de su LoRA o "")
        self.loras: dict[str, list] = {}
        self.originales: dict[int, torch.Tensor] = {}
        self.puesta = ""
        self.modelo.config.tts_model_type = self.modelo.tts_model_type = "custom_voice"
        self.modelo.config.talker_config.spk_id = {}
        self.modelo.config.talker_config.spk_is_dialect = {}
        self.defecto = ""
        self.vectores: dict[str, torch.Tensor] = {}
        self.umbrales: dict[str, float] = {}  # solo las voces calibradas
        self.minimos: dict[str, float] = {}  # desde que duracion se mide cada una
        self.sustituidas: set[str] = set()
        self.huellas: dict[str, str] = {}
        self.anclas: dict[tuple[str, str], object] = {}
        self.sin_ancla: set[tuple[str, str]] = set()  # (carpeta, idioma) por preparar
        self.codigos: list[torch.Tensor] = []
        self.malos = 0  # bloques seguidos que salieron mal
        original = self.modelo.generate

        def con_codigos(*a, **k):
            salida = original(*a, **k)
            self.codigos = [c.detach() for c in salida[0]]
            return salida

        self.modelo.generate = con_codigos

        # Cada 80 ms de audio el modelo grande da un paso; ahi se mira si el
        # grupo sigue haciendo falta.
        self.turno = ""

        def revisar(*_):
            latir()
            if turno_cancelado(self.turno):
                raise Cancelado

        self.modelo.talker.register_forward_pre_hook(revisar)

    def agregar(self, carpeta: Path) -> str:
        clave = os.path.normcase(str(carpeta))
        if clave in self.por_carpeta:
            return clave
        if len(self.por_carpeta) >= MAX_VOCES:
            raise ValueError("demasiadas voces cargadas a la vez")
        ajuste = json.loads((carpeta / "ajuste.json").read_text(encoding="utf-8"))
        if ajuste["modelo_base"] != self.base:
            raise ValueError(f"la voz usa otro modelo base: {ajuste['modelo_base']}")
        # La referencia pertenece a los pesos cargados. No volver a calcular
        # su nombre al guardar si otra version ocupa despues la misma ruta.
        if opciones.anclas:
            self.huellas[clave] = qwen_bloques.huella(carpeta)
        voz = load_file(carpeta / "voz.safetensors")["voz"]
        lora = ""
        if (carpeta / "lora.safetensors").exists():
            self._cargar_lora(clave, ajuste, carpeta / "lora.safetensors")
            lora = clave
        n = len(self.por_carpeta)
        nombre = f"voz{n}"
        with torch.no_grad():
            self.modelo.talker.model.codec_embedding.weight[ID_VOZ + n] = (
                voz[0].to(self.modelo.dtype).to(self.modelo.device)
            )
        # Lo mismo que escribe la receta oficial de Qwen en un modelo afinado.
        self.modelo.config.talker_config.spk_id[nombre] = ID_VOZ + n
        self.modelo.config.talker_config.spk_is_dialect[nombre] = False
        self.modelo.supported_speakers = self.modelo.config.talker_config.spk_id.keys()
        self.por_carpeta[clave] = (nombre, lora)
        self.vectores[clave] = voz[0].to(self.modelo.dtype).to(self.modelo.device)
        umbral = identidad_voz.leer_umbral(carpeta)
        if umbral is not None:
            self.umbrales[clave] = umbral
            self.minimos[clave] = identidad_voz.leer_minimo(carpeta)
        return clave

    def ancla(self, clave: str, idioma: str):
        """El ancla de esa voz en ese idioma, o None. Si falta, queda anotada
        para prepararla cuando no haya nada que leer."""
        if not opciones.anclas or self.malos >= BLOQUES_MALOS or idioma not in qwen_bloques.FRASES_ANCLA:
            return None
        par = (clave, idioma)
        if par not in self.anclas:
            archivo = Path(opciones.anclas) / f"{self.huellas[clave]}_{idioma}.pt"
            ficha = None
            if archivo.exists():
                try:
                    guardada = torch.load(archivo, map_location="cpu", weights_only=True)
                    codigos = guardada["codigos"]
                    texto = guardada["texto"]
                    if texto not in qwen_bloques.FRASES_ANCLA[idioma] or not torch.is_tensor(codigos):
                        raise ValueError("referencia incorrecta")
                    if codigos.ndim != 2 or not codigos.numel():
                        raise ValueError("referencia vacia")
                    ficha = self._ficha(clave, codigos, texto)
                except Exception as error:
                    log(f"ancla ilegible, se hace de nuevo ({type(error).__name__})")
            if ficha is None:
                self.sin_ancla.add(par)
            self.anclas[par] = ficha
        return self.anclas[par]

    def _ficha(self, clave: str, codigos: torch.Tensor, texto: str) -> VoiceClonePromptItem:
        return VoiceClonePromptItem(
            ref_code=codigos.to(self.modelo.device),
            ref_spk_embedding=self.vectores[clave],
            x_vector_only_mode=False,
            icl_mode=True,
            ref_text=texto,
        )

    def preparar_ancla(self) -> None:
        """Lee unas frases con una de las voces sin ancla y guarda la mas
        normal. Se hace una vez por voz e idioma, sin nadie esperando."""
        par = self.sin_ancla.pop()
        clave, idioma = par
        inicio = time.perf_counter()
        frases = qwen_bloques.FRASES_ANCLA[idioma]
        self.poner(self.lora(clave))
        lecturas = []
        for desde in range(0, len(frases), 2):
            textos = frases[desde : desde + 2]
            wavs, tasa = self.qwen.generate_custom_voice(
                text=textos,
                language=[IDIOMAS[idioma]] * len(textos),
                speaker=[self.nombre(clave)] * len(textos),
                temperature=qwen_bloques.TEMPERATURA,
                subtalker_temperature=qwen_bloques.TEMPERATURA,
                non_streaming_mode=True,
                max_new_tokens=240,
            )
            for texto, wav, codigos in zip(textos, wavs, self.codigos):
                if razonable(texto, len(wav) / tasa):
                    lecturas.append((texto, codigos.cpu(), qwen_bloques.tono(np.asarray(wav), tasa)))
        elegida = qwen_bloques.elegir([x[2] for x in lecturas])
        if elegida is None:
            log(f"sin ancla para {Path(clave).name} ({idioma}): se lee frase por frase")
            return
        texto, codigos, _ = lecturas[elegida]
        archivo = Path(opciones.anclas) / f"{self.huellas[clave]}_{idioma}.pt"
        archivo.parent.mkdir(parents=True, exist_ok=True)
        self.anclas[par] = self._ficha(clave, codigos, texto)
        guardar_ancla(archivo, codigos, texto)
        log(f"ancla de {Path(clave).name} ({idioma}) lista en {time.perf_counter() - inicio:.1f} s")

    def leer_bloques(self, textos: list[str], idiomas: list[str], anclas: list, tope: int):
        """Genera cada texto a partir de su ancla. El modelo queda como estaba."""
        config = self.modelo.config
        config.tts_model_type = self.modelo.tts_model_type = "base"
        try:
            return self.qwen.generate_voice_clone(
                text=textos,
                language=idiomas,
                voice_clone_prompt=anclas,
                temperature=qwen_bloques.TEMPERATURA,
                subtalker_temperature=qwen_bloques.TEMPERATURA,
                non_streaming_mode=True,
                max_new_tokens=tope,
            )
        finally:
            config.tts_model_type = self.modelo.tts_model_type = "custom_voice"

    def _cargar_lora(self, clave: str, ajuste: dict, archivo: Path) -> None:
        inject_adapter_in_model(
            LoraConfig(
                r=ajuste["r"],
                lora_alpha=ajuste["lora_alpha"],
                lora_dropout=0.0,
                target_modules=ajuste["target_modules"],
            ),
            self.modelo.talker,
        )
        estado = load_file(archivo)
        set_peft_model_state_dict(self.modelo.talker, {k: v.to(self.modelo.device) for k, v in estado.items()})
        self.modelo.talker.eval()
        self.loras[clave] = sacar_capas_lora(self.modelo.talker)
        # Sin esto, peft avisa al cargar la LoRA de la voz siguiente.
        self.modelo.talker.__dict__.pop("peft_config", None)

    def nombre(self, clave: str) -> str:
        return self.por_carpeta[clave][0]

    def lora(self, clave: str) -> str:
        return self.por_carpeta[clave][1]

    def de_la_orden(self, orden: dict) -> str:
        """La voz que pide una orden; si no pide o no se puede cargar, la del
        arranque: una lectura no se queda muda por una voz."""
        carpeta = orden.get("voz")
        if not carpeta:
            return self.defecto
        try:
            return self.agregar(Path(carpeta))
        except Exception as error:
            self.sustituidas.add(orden["output_file"])
            log(f"no se pudo cargar la voz solicitada ({type(error).__name__}), se usa la inicial sin cache")
            return self.defecto

    @torch.no_grad()
    def poner(self, lora: str) -> None:
        """Deja fundida la LoRA `lora` ("" es ninguna) en los pesos."""
        if lora == self.puesta:
            return
        inicio = time.perf_counter()
        # Primero, los pesos sin ninguna LoRA.
        if self.puesta:
            for capa, a, b, escala in self.loras[self.puesta]:
                if id(capa) not in self.originales:
                    self.originales[id(capa)] = (
                        (capa.weight.float() - diferencia(capa, a, b, escala)).to(capa.weight.dtype).to("cpu")
                    )
                capa.weight.copy_(self.originales[id(capa)])
        if lora:
            for capa, a, b, escala in self.loras[lora]:
                capa.weight.copy_((capa.weight.float() + diferencia(capa, a, b, escala)).to(capa.weight.dtype))
        self.puesta = lora
        log(f"voz entrenada {'puesta' if lora else 'quitada'} en {time.perf_counter() - inicio:.2f} s")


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


def cargar(carpeta: Path) -> Voces:
    ajuste = json.loads((carpeta / "ajuste.json").read_text(encoding="utf-8"))
    # Desde la carpeta local de la cache: con el nombre del modelo, el
    # tokenizador consulta Hugging Face aunque ya tenga todo descargado.
    modelo = ajuste["modelo_base"]
    # Una voz creada con un modelo que la persona bajo trae aqui su carpeta.
    base = modelo if Path(modelo).is_dir() else snapshot_download(modelo, local_files_only=True)
    qwen = Qwen3TTSModel.from_pretrained(base, device_map="cuda:0", dtype=torch.bfloat16, attn_implementation="sdpa")
    voces = Voces(qwen, ajuste["modelo_base"])
    voces.defecto = voces.agregar(carpeta)
    voces.poner(voces.lora(voces.defecto))
    qwen_rapido.activar(qwen.model)
    return voces


def acortar_pausas(audio: np.ndarray, niveles: np.ndarray, tasa: int, tope: float) -> np.ndarray:
    """Deja en `tope` segundos cada silencio interno que dure mas.

    Qwen a veces calla casi un segundo a mitad de frase, mas que la pausa entre
    dos frases. Se quita el centro del silencio y a cada lado queda la mitad
    del tope, nunca menos que MARGEN_S: el silencio se mide con ventanas de
    10 ms, asi que lo que queda pegado a la voz (una s que se apaga, una
    respiracion) no se toca. Solo cuentan los silencios con voz a los dos
    lados: los extremos ya vienen recortados."""
    tope = max(tope, 2 * MARGEN_S)
    conservar = int(tope * tasa)
    izquierda = conservar // 2
    fundido = int(FUNDIDO_S * tasa)
    rampa = np.linspace(1.0, 0.0, fundido, dtype=np.float32)

    callado = np.concatenate([[False], niveles <= UMBRAL_SILENCIO_DB, [False]])
    bordes = np.diff(callado.astype(np.int8))
    partes = []
    desde = 0
    for inicio, fin in zip(np.flatnonzero(bordes == 1), np.flatnonzero(bordes == -1)):
        if inicio == 0 or fin >= len(audio) or fin - inicio <= conservar:
            continue
        corte = inicio + izquierda
        sigue = fin - (conservar - izquierda)
        partes.append(audio[desde:corte])
        partes.append(audio[corte : corte + fundido] * rampa + audio[sigue : sigue + fundido] * rampa[::-1])
        desde = sigue + fundido
    if not partes:
        return audio
    partes.append(audio[desde:])
    return np.concatenate(partes)


def ganancia_para(audio: np.ndarray) -> float:
    """Por cuanto multiplicar para dejar la voz en NIVEL_DB sin pasar de PICO_DB."""
    habla = audio[np.abs(audio) > 10 ** (UMBRAL_SILENCIO_DB / 20)]
    if not habla.size:
        return 1.0
    ganancia = 10 ** (NIVEL_DB / 20) / (np.sqrt(np.mean(habla**2)) + 1e-9)
    return float(min(ganancia, 10 ** (PICO_DB / 20) / np.max(np.abs(audio))))


def pulir(
    audio: np.ndarray, tasa: int, ganancia: float | None = None, sigue: tuple[bool, bool] = (False, False)
) -> tuple[np.ndarray, float]:
    """Quita el silencio de los extremos, acorta los internos largos (con
    --pausa-maxima), iguala el volumen y agrega la pausa final. Devuelve el
    audio y los segundos que se quitaron de los silencios internos. Con
    `ganancia`, el volumen es ese: las frases de un bloque conservan entre si
    el que les dio la voz. `sigue` dice si el audio continua antes o despues
    sin una pausa clara: ese extremo se queda como esta."""
    audio = np.asarray(audio, dtype=np.float32)
    cuadro = int(0.01 * tasa)
    niveles = 20 * np.log10(np.sqrt(np.convolve(audio**2, np.ones(cuadro) / cuadro, mode="same")) + 1e-9)
    con_voz = np.where(niveles > UMBRAL_SILENCIO_DB)[0]
    recortado = 0.0
    if con_voz.size:
        margen = int(MARGEN_S * tasa)
        desde = 0 if sigue[0] else max(0, con_voz[0] - margen)
        hasta = len(audio) if sigue[1] else con_voz[-1] + margen
        audio, niveles = audio[desde:hasta], niveles[desde:hasta]
        if opciones.pausa_maxima > 0:
            antes = len(audio)
            audio = acortar_pausas(audio, niveles, tasa, opciones.pausa_maxima)
            recortado = (antes - len(audio)) / tasa
        audio = audio * (ganancia_para(audio) if ganancia is None else ganancia)
    if sigue[1]:
        return audio, recortado
    return np.concatenate([audio, np.zeros(int(opciones.silencio * tasa), dtype=np.float32)]), recortado


def razonable(texto: str, segundos: float) -> bool:
    esperado = max(0.6, len(texto) * SEGUNDOS_POR_LETRA)
    return 0.35 * esperado <= segundos <= 2.5 * esperado + 1.0


def voz_del_bloque(voces: Voces, ordenes: list[dict], indices: list[int]) -> str:
    """Las frases de un bloque comparten voz, incluida una sustitución."""
    primera = ordenes[indices[0]]
    clave = voces.de_la_orden(primera)
    if primera["output_file"] in voces.sustituidas:
        voces.sustituidas.update(ordenes[i]["output_file"] for i in indices)
    return clave


def generar_bloques(voces: Voces, ordenes: list[dict], hecho: dict) -> list[int]:
    """Genera las ordenes que traen `bloque` y tienen ancla, y suma lo hecho en
    `hecho`. Devuelve los indices de las que faltan: las que no van por
    bloques y las de un bloque que salio raro o no se pudo cortar."""
    sueltas = [i for i, o in enumerate(ordenes) if o.get("bloque") is None]
    por_lora: dict[str, list[tuple[list[int], object]]] = {}
    con_bloque = [i for i, o in enumerate(ordenes) if o.get("bloque") is not None]
    for puestos in qwen_bloques.juntar([ordenes[i] for i in con_bloque]):
        indices = [con_bloque[p] for p in puestos]
        orden = ordenes[indices[0]]
        clave = voz_del_bloque(voces, ordenes, indices)
        ancla = voces.ancla(clave, orden.get("lang", "es"))
        if ancla is None:
            sueltas += indices
        else:
            por_lora.setdefault(voces.lora(clave), []).append((indices, ancla))
    for lora, bloques in por_lora.items():
        voces.poner(lora)
        textos = [" ".join(ordenes[i]["text"].strip() for i in indices) for indices, _ in bloques]
        idiomas = [IDIOMAS[ordenes[indices[0]].get("lang", "es")] for indices, _ in bloques]
        tope = int(CODIGOS_POR_SEGUNDO * (2.5 * max(map(len, textos)) * SEGUNDOS_POR_LETRA + 3))
        wavs, tasa = voces.leer_bloques(textos, idiomas, [a for _, a in bloques], tope)
        for texto, (indices, _), wav in zip(textos, bloques, wavs):
            wav = np.asarray(wav, dtype=np.float32)
            puntos = None
            if razonable(texto, len(wav) / tasa):
                puntos = qwen_bloques.cortes(wav, tasa, [ordenes[i]["text"] for i in indices])
            if puntos is None:
                log(
                    f"bloque de {len(indices)} frase(s) raro o sin cortes "
                    f"({len(wav) / tasa:.1f} s, nivel {np.sqrt(np.mean(wav**2)):.3f}): frase por frase"
                )
                sueltas += indices
                hecho["repetidas"] += len(indices)
                voces.malos += 1
                if voces.malos == BLOQUES_MALOS:
                    log(f"{BLOQUES_MALOS} bloques seguidos mal: desde aqui, frase por frase")
                continue
            voces.malos = 0
            ganancia = ganancia_para(wav)
            bordes = [0, *(int(p * tasa) for p, _ in puntos), len(wav)]
            de_largo = [False, *(largo < qwen_bloques.PAUSA_CLARA_S for _, largo in puntos), False]
            for n, i in enumerate(indices):
                pulido, quitado = pulir(wav[bordes[n] : bordes[n + 1]], tasa, ganancia, (de_largo[n], de_largo[n + 1]))
                sf.write(ordenes[i]["output_file"], pulido, tasa, subtype="PCM_16")
                hecho["audio"] += len(pulido) / tasa
                hecho["recortado"] += quitado
            hecho["bloques"] += 1
    return sorted(sueltas)


def generar(voces: Voces, ordenes: list[dict]) -> dict:
    """Genera el grupo y escribe un WAV por orden. Devuelve los segundos de audio
    escritos (lo que dura al sonar, con la pausa final incluida), cuantas
    frases hubo que repetir y los segundos quitados de los silencios internos."""
    hecho = {"audio": 0.0, "repetidas": 0, "recortado": 0.0, "bloques": 0}
    ordenes = [{**o, "text": qwen_bloques.para_decir(o["text"], o.get("lang", "es"))} for o in ordenes]
    sueltas = generar_bloques(voces, ordenes, hecho)
    if not sueltas:
        return hecho
    ordenes = [ordenes[i] for i in sueltas]
    textos = [o["text"] for o in ordenes]
    idiomas = [IDIOMAS.get(o.get("lang", "es"), "Spanish") for o in ordenes]
    claves = [voces.de_la_orden(o) for o in ordenes]
    tope = int(CODIGOS_POR_SEGUNDO * (2.5 * max(len(t) for t in textos) * SEGUNDOS_POR_LETRA + 3))
    # Las voces con distinta LoRA no comparten pesos: se generan aparte.
    por_lora: dict[str, list[int]] = {}
    for i, clave in enumerate(claves):
        por_lora.setdefault(voces.lora(clave), []).append(i)
    segundos = 0.0
    repetidas = 0
    recortado = 0.0
    # Un grupo por bloques trae mas frases que un lote: sueltas, van por partes.
    partes = [
        (lora, juntas[n : n + opciones.lote])
        for lora, juntas in por_lora.items()
        for n in range(0, len(juntas), opciones.lote)
    ]
    for lora, pendientes in partes:
        voces.poner(lora)
        for intento in range(2):
            wavs, tasa = voces.qwen.generate_custom_voice(
                text=[textos[i] for i in pendientes],
                language=[idiomas[i] for i in pendientes],
                speaker=[voces.nombre(claves[i]) for i in pendientes],
                non_streaming_mode=True,
                max_new_tokens=tope,
            )
            repetir = []
            for i, wav in zip(pendientes, wavs):
                if intento == 0 and not razonable(textos[i], len(wav) / tasa):
                    log(f"duracion rara ({len(wav) / tasa:.1f} s), se repite la posicion {i}")
                    repetir.append(i)
                    continue
                pulido, quitado = pulir(wav, tasa)
                sf.write(ordenes[i]["output_file"], pulido, tasa, subtype="PCM_16")
                segundos += len(pulido) / tasa
                recortado += quitado
            repetidas += len(repetir)
            pendientes = repetir
            if not pendientes:
                break
    hecho["audio"] += segundos
    hecho["repetidas"] += repetidas
    hecho["recortado"] += recortado
    return hecho


def medir_identidad(voces: Voces, ordenes: list[dict]) -> list[float | None]:
    """Diagnóstico optativo sobre WAV terminados. Sin segunda copia del modelo.

    No cambiar el audio ni decidir por un umbral no calibrado. Un valor nulo
    indica evidencia insuficiente, nunca una coincidencia.
    """
    resultado = []
    for orden in ordenes:
        if turno_cancelado(voces.turno):
            raise Cancelado
        if orden["output_file"] in voces.sustituidas:
            resultado.append(None)
            continue
        clave = os.path.normcase(str(Path(orden["voz"]))) if orden.get("voz") else voces.defecto
        referencia = voces.vectores.get(clave)
        if referencia is None:
            resultado.append(None)
            continue
        try:
            audio, tasa = sf.read(orden["output_file"], dtype="float32")
            if audio.ndim != 1 or tasa <= 0 or len(audio) < 2 * tasa:
                resultado.append(None)
                continue
            modelo = voces.modelo
            anterior = modelo.tts_model_type, modelo.config.tts_model_type
            try:
                modelo.tts_model_type = modelo.config.tts_model_type = "base"
                ficha = voces.qwen.create_voice_clone_prompt(ref_audio=(audio, tasa), x_vector_only_mode=True)[0]
            finally:
                modelo.tts_model_type, modelo.config.tts_model_type = anterior
            a = referencia.detach().float().flatten()
            b = ficha.ref_spk_embedding.detach().float().flatten().to(a.device)
            if a.shape != b.shape or not (a.norm() > 0 and b.norm() > 0):
                resultado.append(None)
                continue
            valor = float(torch.nn.functional.cosine_similarity(a, b, dim=0))
            resultado.append(round(valor, 4) if -1.00001 <= valor <= 1.00001 else None)
        except Cancelado:
            raise
        except Exception as error:
            log(f"medición de identidad no disponible ({type(error).__name__})")
            resultado.append(None)
    return resultado


@torch.inference_mode()
def parecidos(voces: Voces, clave: str, trozos: list[np.ndarray], tasa: int) -> list[float]:
    """Coseno entre la referencia de la voz y cada trozo, todos del mismo largo
    y en una sola pasada."""
    if tasa != TASA_HABLANTE:
        raise ValueError("tasa")
    modelo = voces.modelo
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
    vectores = modelo.speaker_encoder(mel.to(modelo.device).to(modelo.dtype)).float()
    referencia = voces.vectores[clave].detach().float().reshape(1, -1).to(vectores.device)
    return torch.nn.functional.cosine_similarity(vectores, referencia, dim=1).tolist()


def vigilar_voz(voces: Voces, ordenes: list[dict]) -> tuple[list[int], int]:
    """Las frases en las que la voz suena a otra, tras repetirlas una vez.

    Solo con una voz calibrada (identidad_voz). Un fallo de la medida deja el
    audio como esta: nunca impide leer."""

    def clave_de(i: int) -> str:
        orden = ordenes[i]
        return os.path.normcase(str(Path(orden["voz"]))) if orden.get("voz") else voces.defecto

    def umbral(i: int) -> float | None:
        # Una voz sustituida ya lleva su aviso.
        return None if ordenes[i]["output_file"] in voces.sustituidas else voces.umbrales.get(clave_de(i))

    def medir(i: int, archivo: str = "") -> float | None:
        if turno_cancelado(voces.turno):
            raise Cancelado
        audio, tasa = sf.read(archivo or ordenes[i]["output_file"], dtype="float32")
        minimo = voces.minimos.get(clave_de(i), identidad_voz.VENTANA_S)
        return identidad_voz.peor_parecido(audio, tasa, lambda x, t: parecidos(voces, clave_de(i), x, t), minimo)

    def repetir(i: int) -> float | None:
        archivo = Path(ordenes[i]["output_file"])
        otra = archivo.with_suffix(".otra.wav")
        suelta = {k: v for k, v in ordenes[i].items() if k != "bloque"}
        try:
            antes = medir(i)
            agudos = identidad_voz.agudos_db(*sf.read(str(archivo), dtype="float32"))
            generar(voces, [{**suelta, "output_file": str(otra)}])
            nuevo = medir(i, str(otra))
            otra_medida = "sin medir" if nuevo is None else f"{nuevo:.3f}"
            log(f"voz dudosa en la posicion {i}: {antes:.3f}, agudos {agudos:.0f} dB, otra toma {otra_medida}")
            if nuevo is None or nuevo <= antes:
                return antes
            otra.replace(archivo)
            return nuevo
        finally:
            otra.unlink(missing_ok=True)

    try:
        return identidad_voz.vigilar(list(range(len(ordenes))), umbral, medir, repetir)
    except Cancelado:
        raise
    except Exception as error:
        log(f"vigilancia de la voz no disponible ({type(error).__name__})")
        return [], 0


def medir_grupo(voces: Voces, ordenes: list[dict]) -> dict:
    """Genera el grupo, lo anota en el registro y devuelve sus medidas."""
    grupo = ordenes[0].get("grupo") if ordenes else None
    otros_antes = memoria_de_otros_gb()
    cpu_antes = tiempos_cpu()
    muestra = MuestraTarjeta()
    inicio = time.perf_counter()
    voces.sustituidas.clear()
    voces.turno = str(ordenes[0].get("turno") or "") if ordenes else ""
    try:
        hecho = generar(voces, ordenes)
        diagnostico = {}
        dudosas: list[int] = []
        if voces.umbrales:
            comienzo = time.perf_counter()
            dudosas, otras = vigilar_voz(voces, ordenes)
            hecho["repetidas"] += otras
            diagnostico["voz_dudosa"] = dudosas
            diagnostico["vigilar_ms"] = round((time.perf_counter() - comienzo) * 1000, 1)
        if opciones.medir_identidad:
            comienzo = time.perf_counter()
            diagnostico["similitud_voz"] = medir_identidad(voces, ordenes)
            diagnostico["identidad_ms"] = round((time.perf_counter() - comienzo) * 1000, 1)
    except Cancelado:
        log(f"grupo {grupo} cancelado a los {time.perf_counter() - inicio:.1f} s: ya no hacia falta")
        return {"grupo": grupo, "s": round(time.perf_counter() - inicio, 3), "cancelado": True}
    finally:
        voces.turno = ""
        gasto = time.perf_counter() - inicio
        tarjeta = muestra.terminar()
    cpu = uso_cpu(cpu_antes, tiempos_cpu())
    otros = memoria_de_otros_gb()
    audio = hecho["audio"]
    # Factor: segundos de generacion por segundo de audio. Por encima de 1, el
    # grupo tarda mas en generarse que en sonar.
    factor = gasto / audio if audio > 0 else None

    # La primera parte de la linea no cambia: la lee tools\resumen_esperas.ps1.
    texto_factor = f"{factor:.2f}" if factor else "-"
    partes = [f"{len(ordenes)} frase(s) en {gasto:.1f} s, {audio:.1f} s de audio, factor {texto_factor}"]
    if hecho["bloques"]:
        partes.append(f"{hecho['bloques']} bloque(s)")
    if grupo:
        partes.append(f"grupo {grupo}")
    if cpu is not None:
        partes.append(f"procesador {cpu:.0f} %")
    partes.append(f"tarjeta de otros {otros:.1f} GB")
    if tarjeta and tarjeta.get("uso_pct") is not None:
        partes.append(f"tarjeta {tarjeta['uso_pct']:.0f} % a {tarjeta.get('mhz') or 0:.0f} MHz")
    log(", ".join(partes))

    return {
        "grupo": grupo,
        "s": round(gasto, 3),
        "audio_s": round(audio, 3),
        "factor": round(factor, 3) if factor else None,
        **diagnostico,
        "repetidas": hecho["repetidas"],
        # Posiciones dentro de este intento, nunca rutas, referencias ni texto.
        # Una frase dudosa cuenta igual: ni se guarda ni se calla.
        "voz_sustituida": [
            i for i, orden in enumerate(ordenes) if orden["output_file"] in voces.sustituidas or i in dudosas
        ],
        "bloques": hecho["bloques"],
        "recorte_s": round(hecho["recortado"], 3),
        "cpu_pct": cpu,
        "otros_gb": round(otros_antes, 2),
        "otros_gb_despues": round(otros, 2),
        "tarjeta": tarjeta,
    }


def leer_entrada(cola: queue.Queue) -> None:
    for linea in open(sys.stdin.fileno(), encoding="utf-8", closefd=False):
        if linea.strip():
            cola.put(linea)
    cola.put(None)


def marcar_listo() -> None:
    """Avisa a Read Aloud de que ya puede mandar ordenes sin esperar la carga:
    mientras este archivo no exista, lee con Piper. Se borra al terminar."""
    if not opciones.listo:
        return
    archivo = Path(opciones.listo)
    archivo.write_text(opciones.clave or str(os.getpid()), encoding="ascii")
    atexit.register(quitar_listo, archivo, opciones.clave or str(os.getpid()))


def quitar_listo(archivo: Path, clave: str) -> None:
    """Un servidor que tarda en cerrarse no debe borrar el aviso del que ya lo
    reemplazo: Read Aloud seguiria leyendo con Piper con la voz ya cargada."""
    try:
        if archivo.read_text(encoding="ascii").strip() == clave:
            archivo.unlink()
    except OSError:
        pass


def probar() -> int:
    """Si la voz de --voz lee una frase (setup.ps1 -ImportVoice): se oye algo y
    dura lo que deberia."""
    if not crear_voz_qwen.marcar_tarjeta(opciones.marca):
        protocolo.write("La tarjeta grafica esta ocupada por otro paso.\n")
        return 2
    if opciones.marca:
        time.sleep(REVISION_S + 2)  # lo que la voz abierta tarda en ver la marca
    carpeta = Path(opciones.voz)
    try:
        idioma = json.loads((carpeta / "ajuste.json").read_text(encoding="utf-8")).get("idioma") or "es"
        voces = cargar(carpeta)
        frase = qwen_bloques.FRASES_ANCLA.get(idioma, ["1, 2, 3, 4, 5, 6, 7, 8, 9, 10."])[0]
        generar(voces, [{"text": frase, "lang": idioma, "output_file": opciones.prueba}])
        audio, tasa = sf.read(opciones.prueba, dtype="float32")
    except Exception as error:
        log(f"la voz no sirve: {error!r}")
        protocolo.write(f"La voz no pudo leer una frase: {str(error)[:200]}\n")
        return 1
    if not razonable(frase, len(audio) / tasa) or float(np.abs(audio).max()) < 0.01:
        protocolo.write("La voz no leyo bien una frase de prueba.\n")
        return 1
    return 0


def preparar(inicio: float) -> Voces:
    """Carga el modelo y lo calienta: ninguna lectura debe pagar esa espera."""
    voces = cargar(Path(opciones.voz))
    log(f"pesos listos en {time.perf_counter() - inicio:.1f} s")
    # El modelo chico se graba una vez por tamano de grupo; se hace aqui para
    # que ninguna lectura pague esa espera.
    # El grafo depende tambien de la temperatura, y hay que grabarlo con la voz
    # normal: al grabarlo leyendo con un ancla, CUDA da error.
    calentar = [(n, {}) for n in sorted({1, min(2, opciones.lote), opciones.lote})]
    if opciones.anclas:
        fija = {"temperature": qwen_bloques.TEMPERATURA, "subtalker_temperature": qwen_bloques.TEMPERATURA}
        calentar += [(n, fija) for n in range(1, MAX_BLOQUES + 1)]
    for lote, muestreo in calentar:
        voces.qwen.generate_custom_voice(
            text=["Hola."] * lote,
            language=["Spanish"] * lote,
            speaker=[voces.nombre(voces.defecto)] * lote,
            non_streaming_mode=True,
            max_new_tokens=40,
            **muestreo,
        )
    if voces.defecto in voces.umbrales:
        # La primera medida tarda segundos: que no la pague una lectura.
        try:
            ruido = np.random.default_rng(1).normal(0, 0.1, 2 * TASA_HABLANTE)
            for cuantos in (1, 4):
                parecidos(voces, voces.defecto, [ruido] * cuantos, TASA_HABLANTE)
        except Exception as error:
            log(f"vigilancia de la voz no disponible ({type(error).__name__})")
    torch.cuda.empty_cache()
    for idioma in qwen_bloques.FRASES_ANCLA:
        voces.ancla(voces.defecto, idioma)
    log(f"modelo cargado en {time.perf_counter() - inicio:.1f} s")
    return voces


def main() -> int:
    if opciones.prueba:
        return probar()
    inicio = time.perf_counter()
    with SinRetenerRam():
        voces = preparar(inicio)
    marcar_listo()
    otros_al_cargar = memoria_de_otros_gb()
    log(f"memoria de la tarjeta en uso por otros al cargar: {otros_al_cargar:.1f} GB")

    cola: queue.Queue = queue.Queue()
    threading.Thread(target=leer_entrada, args=(cola,), daemon=True).start()
    ultima = time.monotonic()
    while True:
        try:
            linea = cola.get(timeout=REVISION_S)
        except queue.Empty:
            if voces.sin_ancla:
                try:
                    voces.preparar_ancla()
                except Exception as error:
                    log(f"no se pudo preparar el ancla: {error!r}")
                torch.cuda.empty_cache()
                continue
            quieto = time.monotonic() - ultima
            if opciones.inactivo > 0 and quieto >= opciones.inactivo * 60:
                log("sin ordenes, termino para liberar la tarjeta grafica")
                return SALIDA_INACTIVO
            if tarjeta_pedida():
                log("otro paso marco la tarjeta grafica como ocupada: termino para dejarsela")
                return SALIDA_MARCA
            # Si al cargar ya habia otro programa usando la tarjeta, la base
            # baja cuando la suelta: asi se cede tambien la proxima vez.
            ahora = memoria_de_otros_gb()
            otros_al_cargar = min(otros_al_cargar, ahora)
            otros = ahora - otros_al_cargar
            if quieto >= QUIETO_ANTES_DE_CEDER_S and otros >= CEDER_SI_OTROS_GB:
                log(f"otro programa usa {otros:.1f} GB mas de la tarjeta grafica: termino para dejarsela")
                return SALIDA_OTRO_PROGRAMA
            continue
        if linea is None:
            return SALIDA_ENTRADA_CERRADA
        ultima = time.monotonic()
        ordenes = []
        medidas: dict = {}
        try:
            # Con la consola de Windows en UTF-8, quien escribe en la entrada
            # puede anteponer una marca BOM a la primera linea.
            datos = json.loads(linea.lstrip("﻿"))
            ordenes = datos if isinstance(datos, list) else [datos]
            medidas = medir_grupo(voces, ordenes)
        except Exception as error:  # una orden mala no debe tumbar el proceso
            # Una excepcion del modelo puede incluir la entrada privada.
            log(f"error: {type(error).__name__}")
            medidas["error"] = type(error).__name__
        # Una ruta por orden, como Piper, aunque haya fallado: Read Aloud
        # comprueba que el WAV exista. La primera lleva las medidas del grupo.
        for n, orden in enumerate(ordenes):
            ruta = orden.get("output_file", "")
            if n == 0 and medidas:
                ruta += "\t" + json.dumps(medidas, ensure_ascii=True)
            protocolo.write(ruta + "\n")
        protocolo.flush()
        # PyTorch se queda con la memoria que reservo para el grupo. Soltarla
        # deja la voz en 5,0 GB de la tarjeta despues de leer, en vez de 7,0,
        # a la misma velocidad (ADR 0016): es el sitio que el traductor o
        # otro programa necesitan. Va despues de avisar, para no retrasar el
        # audio.
        torch.cuda.empty_cache()


if __name__ == "__main__":
    sys.exit(main())
