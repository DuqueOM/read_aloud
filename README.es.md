# Read Aloud

[![CI](https://github.com/DuqueOM/read_aloud/actions/workflows/ci.yml/badge.svg)](https://github.com/DuqueOM/read_aloud/actions/workflows/ci.yml)

[English](README.md) · Español

<p align="center">
  <img src="docs/media/demo.gif" width="800" alt="Se selecciona el texto de demostración y se lee, con cada frase y cada palabra resaltadas en el panel; después se traduce un texto en inglés y se lee en español, con el original debajo">
</p>

Con sonido: los términos técnicos en español y el cambio a la voz en inglés y
de vuelta ([descarga el video completo, de 55 segundos](docs/media/demo.mp4),
con la traducción).

https://github.com/user-attachments/assets/59986ab1-2789-42c1-a016-11651bd9fa13

Lee en voz alta el texto que tengas seleccionado, con un atajo de teclado y
voces neuronales que corren en tu propia máquina. Con las voces instaladas,
puedes leer sin conexión y sin cuenta. La instalación y la búsqueda de
actualizaciones sí usan Internet. [Privacidad y conexiones](docs/privacidad.md).

Está pensado para leer mientras trabajas: distingue el español del inglés
dentro de un mismo texto y pronuncia los términos técnicos como los dirías tú,
no como los leería un lector que no sabe inglés.

```
Ctrl+Alt+V          leer lo que esté seleccionado (no hace falta copiarlo)
Ctrl+Alt+X          detener
Ctrl+Alt+P          pausar o continuar
Ctrl+Alt+,          retroceder 10 segundos
Ctrl+Alt+.          avanzar 10 segundos
Ctrl+Alt+R y L      más rápido o más lento
Ctrl+Alt+T          traducir lo seleccionado y leer la traducción
```

Todo, paso a paso y sin nada técnico, en la [guía de uso](docs/guia.md)
(también en Ajustes, Acerca de, y en el menú del icono de la bandeja).

En los teclados en español Ctrl+Alt es lo mismo que AltGr, así que los atajos
de fábrica evitan las teclas que con AltGr escriben algo (Ctrl+Alt+Q quitaría
la @ en el teclado latinoamericano). Si eliges una de esas, Read Aloud no la
activa y te dice por qué.

Read Aloud deja un icono en la bandeja del sistema, junto al reloj: muestra
que está activo, abre los ajustes y "Salir de Read Aloud" lo cierra del todo.
Cada atajo se cambia desde los ajustes (haz clic en él y pulsa la combinación
nueva).

Mientras lee aparece una barra pequeña sobre todas las ventanas, con pausa,
avance, retroceso, velocidad y posición. Se cierra sola al terminar.

![La barra flotante mientras lee](docs/media/player.png)

El botón `≡` de esa barra despliega el texto que se está leyendo, con la frase
que suena resaltada y lo ya leído atenuado. Así no te pierdes aunque cambies
de ventana. Un clic sobre una frase salta a ella, y el texto se puede
seleccionar y copiar con el clic derecho. Con el texto abierto, la ventana
cambia de tamaño desde cualquiera de sus lados y esquinas. Se mueve con la
pestaña de arriba.

![El panel de texto: la frase que suena resaltada y lo ya leído atenuado](docs/media/panel.png)

`Ctrl+Alt+T` traduce lo seleccionado del inglés al español o al revés (o entre
los idiomas que agregues), también sin conexión, y lo lee con la voz del otro
idioma. El panel muestra cada frase
traducida en grande con su original en pequeño justo debajo, resaltados al
mismo tiempo, y se llena mientras se traduce: la primera frase suena
enseguida. Hay dos niveles, uno básico para cualquier equipo y uno alto con un
modelo de lenguaje, y un modo subtítulos que lee el original con la traducción
debajo de cada frase; se cambia desde el reproductor sin perder por dónde iba.
La palabra que se está diciendo se resalta dentro de su frase. Ver
[docs/traduccion.md](docs/traduccion.md).

![El panel con una traducción: el texto en español en grande y el original en inglés debajo](docs/media/traduccion.png)

El botón de la tuerca (o el acceso directo del escritorio que puede crear el
instalador) abre los ajustes, por categorías y con buscador. Todo se aplica al
instante, sin reiniciar: el idioma, el tema y el color de acento, la opacidad,
el tamaño y la letra; los idiomas instalados y la voz de cada uno, también las
tuyas; las pausas; la traducción; los atajos de teclado; y un diccionario de
pronunciación donde puedes buscar cualquier palabra, cambiar cómo se dice en
cada idioma y con cada voz, y probarla. En «Descargas y reparación» se baja,
se quita o se repara cada pieza por separado: voces, traductores y
diccionario. Ver
[docs/configuracion.md](docs/configuracion.md#panel-de-ajustes).

<p align="center">
  <img src="docs/media/ajustes.png" width="31%" alt="Los ajustes: idioma, tema, color, tamaño y panel de texto">
  <img src="docs/media/ajustes_idiomas.png" width="31%" alt="Los ajustes: idiomas y voces">
  <img src="docs/media/ajustes_descargas.png" width="31%" alt="Los ajustes: descargas y reparación">
</p>

## Qué tiene por dentro

- **Un proceso residente en vez de un script por atajo.** El atajo no arranca
  PowerShell: escribe en la tubería con nombre de un proceso que mantiene un
  `piper.exe` por idioma con su modelo ya cargado. La orden se acepta en 20 a
  80 ms y la primera frase se sintetiza en 60 a 200 ms; antes, solo arrancar
  PowerShell tardaba de 400 a 800 ms, y el modelo se volvía a cargar en cada
  fragmento.
- **Lectura frase a frase.** Cada fragmento es una frase: la primera suena en
  cuanto está lista mientras se generan las siguientes, y el panel resalta
  justo lo que se oye.
- **Pausas según la estructura.** Antes de partirlo, el texto se lee como lo
  que es (títulos, párrafos, filas de tabla, viñetas), y cada tipo de bloque
  tiene su pausa.
- **Idioma por frase, palabras por diccionario.** Cada frase elige su idioma
  por sus palabras funcionales, su ortografía y su morfología, con puntajes
  normalizados por longitud para poder comparar una frase corta con un
  párrafo largo. Una palabra suelta en inglés no cambia la voz: un diccionario
  de 250 términos la reescribe con ortografía española.
- **Traducción local en dos niveles.** Bergamot de Mozilla en cualquier equipo
  y, si cabe, Hy-MT2 de Tencent con llama.cpp, elegidos en cada traducción
  según la memoria libre de la tarjeta y la RAM. Con un modelo de lenguaje, la
  primera frase se traduce sola y suena mientras se traduce el resto. La
  calidad se midió con dos jueces a ciegas sobre 20 textos, y el tiempo hasta
  el primer sonido y el freno de la voz en cada combinación
  ([ADR 0016](docs/adr/0016-traduccion-local.md)). Cada frase queda con la
  suya debajo (el modelo de lenguaje sigue traduciendo el párrafo entero, por
  el contexto); en el modo subtítulos se lee el original con la voz de su
  idioma y la traducción va debajo, resaltada al mismo tiempo.
- **Un diccionario en el panel de texto, sin conexión.** Ctrl+clic en una
  palabra: su pronunciación, la traducción que le corresponde en su frase, la
  definición y los demás significados con ejemplos, con «Escuchar» y «Guardar» (un archivo
  CSV para Anki). Open English WordNet y WikDict, unos 15 MB
  ([ADR 0017](docs/adr/0017-diccionario-en-el-panel.md)).
- **Hecho a la medida del equipo.** El instalador mide qué tan rápido habla
  cada voz en ese equipo y usa una más ligera si la de calidad alta haría
  esperar la lectura, y muestra su avance sin abrir una consola. Todo se baja
  de versiones fijas y se comprueba con SHA-256.
- **Lo ya leído no se genera dos veces.** El audio de cada frase y cada
  traducción se guardan unos minutos: releer un texto, o una parte, copia el
  audio en vez de volver a generarlo.
- **Más idiomas, como paquetes.** Francés, alemán, portugués e italiano se
  agregan con su voz, su detección, su traducción y su diccionario. Cada uno es
  un archivo de datos, no código, y pasa unas pruebas con límites fijados antes
  de medir: la voz básica en italiano no los pasó y no se ofrece
  ([ADR 0018](docs/adr/0018-paquetes-de-idiomas.md)).
- **Tres clases de voz por idioma.** La básica en cualquier equipo: Piper
  y, si el equipo la genera con holgura, Kokoro, más natural en español e
  inglés y sin tarjeta gráfica; la
  de alta calidad (Qwen3-TTS sin entrenar) en una tarjeta de 8 GB; y las tuyas:
  desde un archivo, desde una grabación de 10 a 30 segundos o entrenada.
- **Una voz propia, opcional.** Un proceso que saca la voz de una persona de
  grabaciones donde hablan varias, limpia y transcribe el audio y afina
  [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) con LoRA, corrigiendo tres
  errores de la receta oficial. Para leer en tiempo real en una tarjeta de
  8 GB, las capas LoRA se funden en los pesos, los 15 pasos del predictor
  chico de códigos se repiten como un CUDA graph y las frases se generan en
  grupo. La generación pasa de 3.76 a 0.34 veces lo que dura el audio, con
  las predicciones comprobadas contra la librería.
- **Decisiones por escrito.** Cada decisión importante es un
  [ADR](docs/adr/README.md) con sus medidas y las alternativas descartadas.

## Qué necesitas

| Requisito | Detalle |
|---|---|
| Windows | 10 u 11, 64 bits |
| Windows PowerShell | 5.1, el que ya viene con Windows |
| Espacio en disco | Unos 210 MB para el motor y dos voces, 112 MB para la traducción básica y 50 MB para el diccionario. Cada idioma más, de 120 a 190 MB |
| 12 GB de RAM y un procesador con AVX2 | Solo para la traducción de mejor calidad (1,17 GB), que es opcional |
| Tarjeta NVIDIA de 8 GB | Solo para las voces de alta calidad y las propias, y para el modelo grande de traducción; todo opcional |

No hace falta ser administrador. Nada se instala fuera de la carpeta del
repositorio y de tu carpeta de Inicio.

## Instalación

**La forma fácil (no hace falta saber programar).** Descarga
`ReadAloud-Setup-<versión>.exe` del
[último release](https://github.com/DuqueOM/read_aloud/releases/latest), ábrelo
y sigue el asistente. Se instala solo para tu usuario (sin permisos de
administrador), descarga las voces (unos 200 MB, una sola vez) y, si dejas
marcada la casilla, abre Read Aloud cada vez que inicias sesión. Después,
selecciona cualquier texto y pulsa `Ctrl+Alt+V`.

El instalador no está firmado (un certificado cuesta dinero cada año), así que
la primera vez Windows SmartScreen puede decir "Windows protegió su PC": pulsa
"Más información" y luego "Ejecutar de todas formas". Junto al instalador hay
un archivo `.sha256` con su suma de comprobación, para verificar que la
descarga está íntegra:

```powershell
(Get-FileHash .\ReadAloud-Setup-1.2.0.exe).Hash
```

El instalador puede dejar un acceso directo en el escritorio que abre los
ajustes (sin leer nada), y el menú Inicio trae "Ajustes de Read Aloud",
"Cerrar Read Aloud", "Instalar o reparar las voces" y "Desinstalar Read Aloud"
(también en "Aplicaciones" de la Configuración de Windows; pregunta si quieres
conservar tus ajustes y tu diccionario).

El instalador descarga el motor de voz y las voces (unos 200 MB). Si falla
(sin internet, un firewall o un antivirus de por medio), te lo dice, y Read
Aloud ofrece descargarlos la primera vez que lo abras; también puedes usar
"Instalar o reparar las voces" del menú Inicio. Lo que pasó queda en
`read_aloud_piper\runtime\setup.log` (lo primero que hay que mandar si pides
ayuda).

En la página de tareas eliges la traducción, con el tamaño y la licencia de
cada parte: la básica (112 MB) viene marcada; la de mejor calidad (1,17 GB),
marcada si tu equipo puede usarla, o desmarcada y con la razón; y el modelo
grande para la tarjeta gráfica (4,6 GB), ofrecido si tienes una NVIDIA de 8 GB
o más. Todo se comprueba con sha256 antes de instalarlo. Si la traducción
falla, la lectura funciona igual y el instalador te dice cómo reintentar. Ver
[docs/traduccion.md](docs/traduccion.md#instalación).

**Actualizar.** Instalar una versión nueva sobre la anterior conserva tus
ajustes, tu diccionario de pronunciación, `config/settings.psd1` y
`config/settings.local.psd1`. Los diccionarios de fábrica
(`config/terms_*.tsv`) se reemplazan por los nuevos; los anteriores quedan en
`copia_de_config_anterior`, sin escribir encima de copias previas. Read Aloud consulta GitHub al abrirse y una vez al
día; si hay una versión nueva, la baja, comprueba su SHA-256 y la instala cuando
no estás leyendo. La consulta no incluye tu texto ni el audio. Para evitar
consultas automáticas, abre Ajustes > Acerca de y apaga «Actualizar solo»
y después «Avisarme cuando haya una versión nueva».

**Desde el repositorio (para desarrolladores):**

```powershell
git clone https://github.com/DuqueOM/read_aloud.git
cd read_aloud
.\setup.ps1
.\install_startup.ps1
```

`setup.ps1` descarga el motor Piper y los modelos de voz, que no están en el
repositorio porque pesan demasiado para Git. `install_startup.ps1` deja los
atajos y el motor activos cada vez que inicias sesión en Windows. Si lo
cierras, se abre de nuevo con **Read Aloud**, en el escritorio o en el menú
Inicio.

Si PowerShell se niega a ejecutar los scripts, ábrelos así una sola vez:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
```

Comprueba que todo quedó bien:

```powershell
.\read_aloud.ps1 -Diagnose
```

## Cómo se usa

Selecciona texto en cualquier programa y pulsa `Ctrl+Alt+V`. También
funciona desde la consola:

```powershell
.\read_aloud.ps1                                   # lee el portapapeles
.\read_aloud.ps1 -InputText "Hola, buenos dias"    # lee un texto concreto
.\read_aloud.ps1 -Stop                             # detiene
.\read_aloud.ps1 -Toggle                           # pausa o continua
.\read_aloud.ps1 -Language English                 # fuerza el idioma (o fr, de, pt, it)
.\read_aloud.ps1 -Translate                        # traduce el portapapeles y lee la traduccion
.\read_aloud.ps1 -MeasureDevice                    # mide los traductores de este equipo
.\read_aloud.ps1 -ShowPlan                         # muestra la segmentacion, sin leer
.\read_aloud.ps1 -ListVoices                       # voces instaladas
.\read_aloud.ps1 -Diagnose                         # revisa la instalacion
```

`-ShowPlan` es la herramienta para entender por qué una frase sonó en un
idioma y no en otro. Muestra el texto ya partido, con la voz asignada a cada
parte y sin reproducir nada.

![Salida de -ShowPlan para el texto de demostración](docs/media/showplan.png)

## Cómo está armado

```
Ctrl+Alt+V                   read_aloud.ps1
  (proceso residente)          (consola)
        |                          |
        +----------+---------------+
                   |
          tuberia read_aloud_pipe
                   |
        read_aloud_daemon.ps1
        proceso residente
                   |
        +----------+----------+---------------------+---------------------+
        |                     |                     |                     |
   piper.exe es          piper.exe en        servidor_qwen.py      translateLocally.exe
   (modelo cargado)      (modelo cargado)    (voz propia, opcional) llama-server.exe
                                                                   (traducción)
                   |
        reproductor flotante
```

El proceso residente tiene cuatro hilos: la tubería, que encola lo que llega;
la síntesis, que le pasa cada fragmento al motor de su idioma; la traducción,
que abre los traductores cuando hacen falta; y la interfaz, con la ventana del
reproductor. Un mutex con nombre deja una sola instancia.
En reposo, la síntesis espera un evento en vez de mirar su cola, y el pulso de
la ventana baja de 60 a 250 ms: unos 16 ms de procesador cada 20 s.

Detalle completo en [docs/como-funciona.md](docs/como-funciona.md).

## Idiomas

El texto se divide en frases y cada frase elige su idioma. Las frases
contiguas del mismo idioma se agrupan y se leen con la voz correspondiente,
así que un párrafo en inglés dentro de un texto en español suena en inglés.

Una palabra suelta en inglés no cambia la voz. Cambiar de voz por una sola
palabra suena peor que ajustar la escritura, así que esos términos se
reescriben con ortografía española antes de leerlos: `deploy` se convierte en
`diplói`, `cache` en `caché`, `pull request` en `pul rikuést`.

Ese diccionario es un archivo de texto que puedes editar:
[config/terms_es.tsv](config/terms_es.tsv). Trae 250 términos de programación
y trabajo. Más detalles en [docs/idiomas.md](docs/idiomas.md).

**Francés, alemán, portugués e italiano (demo)** se agregan en el instalador o
después en Ajustes > Idiomas y voces: voz del idioma, detección, traducción y
diccionario, todo sin conexión. Son demos: ningún hablante los ha revisado, solo
pruebas automáticas y jueces de IA. El italiano se lee solo con la voz de alta
calidad, que pide una tarjeta NVIDIA de 8 GB.

## Ajustes

Lo más común se cambia desde el botón de la tuerca del reproductor. El resto
está en [config/settings.psd1](config/settings.psd1): velocidad, voces, tamaño
de los fragmentos, pausas y segundos de salto. Lo que es de tu equipo, como la
carpeta de la voz propia, va en `config/settings.local.psd1`, que Git ignora.

Nada de lo que cambias en el panel pide reiniciar (solo el idioma de la
interfaz reinicia el lector, solo). Después de editar `settings.psd1` a mano,
cierra el proceso desde la consola, o con "Cerrar Read Aloud" del menú Inicio, y
la próxima lectura lo vuelve a arrancar:

```powershell
. .\lib\ReadAloud.Core.ps1
Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
```

Referencia de cada valor en [docs/configuracion.md](docs/configuracion.md).

## Si algo falla

Empieza siempre por `.\read_aloud.ps1 -Diagnose`. El registro del proceso
residente está en `read_aloud_piper\runtime\daemon.log`.

Los casos frecuentes y su solución están en
[docs/problemas.md](docs/problemas.md).

## Voz personalizada

Además de las voces de Piper, Read Aloud puede leer con
[Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS): con la voz de alta calidad de
cada idioma, con una creada desde una grabación de 10 a 30 segundos, o con una
entrenada con tus grabaciones. Todas necesitan una tarjeta NVIDIA de 8 GB y su
propia instalación (unos 9 GB). Se eligen en Ajustes > Idiomas y voces; si falta
la tarjeta o la voz, se lee con Piper como siempre.

- [docs/idiomas.md](docs/idiomas.md#las-voces-de-cada-idioma) explica las tres
  clases de voz y cómo agregar una desde un archivo o una grabación.

- [docs/voz-personalizada.md](docs/voz-personalizada.md) explica, paso a paso,
  cómo sacar una voz de grabaciones donde habla junto a otras, entrenarla y
  usarla en Read Aloud. El código está en `voz_personalizada/`.
- [docs/configuracion.md](docs/configuracion.md#voz-propia-con-qwen3-tts)
  tiene los ajustes de la voz propia.
- [docs/adr/](docs/adr/README.md) reúne las decisiones importantes del proceso
  y por qué se tomaron.

## Desarrollo

La lógica del texto y los ajustes tienen pruebas de [Pester](https://pester.dev),
con planes de lectura de referencia para textos de ejemplo. Corren en Windows
PowerShell 5.1 y en PowerShell 7:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_pester.ps1
```

[tests/README.md](tests/README.md) explica cómo correrlas y cómo actualizar
los planes de referencia. [pre-commit](https://pre-commit.com) revisa cada
commit con gitleaks, ruff y PSScriptAnalyzer; el CI corre las mismas
revisiones y busca secretos en todo el historial.

## Estructura del repositorio

```
read_aloud.ps1              Punto de entrada
read_aloud_daemon.ps1       Proceso residente y reproductor
lib/ReadAloud.Hotkeys.ps1   Atajos de teclado
stop_read_aloud.ps1         Detener
setup.ps1                   Instala el motor, las voces y la traduccion
install_startup.ps1         Arranque automatico con Windows
config/settings.psd1        Ajustes
config/terms_es.tsv         Diccionario de pronunciacion (terms_en.tsv, el de ingles)
config/idiomas.psd1         Catalogo de idiomas, voces y diccionarios, con su sha256
config/idiomas/             Palabras y reglas de cada idioma
config/traduccion.psd1      Lo que se descarga para la traduccion, con su sha256
lib/ReadAloud.Core.ps1      Rutas, ajustes, audio y comunicacion
lib/ReadAloud.Text.ps1      Idioma, segmentacion y normalizacion
lib/ReadAloud.Languages.ps1 Catalogo de idiomas: activos, principal y segundo
lib/ReadAloud.Voices.ps1    Voces de Piper, la mas rapida para un equipo lento y Kokoro
lib/servidor_kokoro.ps1     La voz Kokoro en el procesador (motor: ReadAloud.Kokoro.cs)
lib/ReadAloud.VoiceModels.ps1  Voces de alta calidad y propias de cada idioma
lib/ReadAloud.Player.ps1    Reproductor: duraciones, saltos y velocidad
lib/ReadAloud.Translate.ps1 Traduccion: troceo, eleccion del traductor y memoria
lib/ReadAloud.Translators.ps1  translateLocally y llama-server
lib/ReadAloud.Dictionary.ps1  Diccionario del panel
lib/ReadAloud.Cache.ps1     Audio y traducciones guardados
lib/ReadAloud.Events.ps1    Registro de eventos
lib/ReadAloud.Settings.ps1  Panel de ajustes
lib/ReadAloud.SettingsDownloads.ps1  Su pagina de descargas y reparacion
lib/ReadAloud.Components.ps1  Estado, sumas y retiro de cada pieza
lib/ReadAloud.Theme.ps1     Temas y colores
lib/ReadAloud.Strings.ps1   Textos de la interfaz en ingles
lib/ReadAloud.Update.ps1    Actualizaciones y diagnostico
lib/ReadAloud.Setup.ps1     Avance y errores de la instalacion
lib/servidor_qwen.py        Proceso de las voces de Qwen3-TTS
lib/crear_voz_qwen.py       Prepara una voz desde una muestra o una grabacion
lib/qwen_rapido.py          Generacion en tiempo real de Qwen3-TTS
lib/qwen_bloques.py         Varias frases de corrido, cortadas despues
instalador/                 Instalador de Windows (Inno Setup)
docs/                       Documentacion
docs/adr/                   Registro de decisiones
voz_personalizada/          Proceso para crear una voz propia
tests/                      Pruebas de Pester y de Python
tools/                      Revisiones del pre-commit y del CI
read_aloud_piper/           Motor, voces y traductores (lo crea setup.ps1)
```

## Apoya el proyecto

Si te sirve la app, apóyame con una estrella en GitHub o compartiendo el
repositorio con alguien que pueda necesitarlo. El código es gratis, pero el
cariño y el tiempo que hay en cada detalle es lo que le da valor a lo que
hacemos, por simple o pequeño que sea.

## Comentarios y contacto

¿Encontraste un error, tienes una idea o una sugerencia? Abre una
[incidencia](https://github.com/DuqueOM/read_aloud/issues) para que otras
personas la vean y la completen, o escríbeme directamente a
[duqueortegamutis@gmail.com](mailto:duqueortegamutis@gmail.com). Leo todo.

## Créditos y licencia

El motor de voz es [Piper](https://github.com/rhasspy/piper), de Rhasspy, con
licencia MIT. Las voces vienen de
[rhasspy/piper-voices](https://huggingface.co/rhasspy/piper-voices) y cada una
tiene su propia licencia, indicada en su ficha. La voz natural sin tarjeta
gráfica es [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M), con
licencia Apache-2.0.

La voz propia usa [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) y
[Qwen3-ASR](https://github.com/QwenLM/Qwen3-ASR), de Qwen, con licencia
Apache-2.0. Las demás herramientas del proceso están en
[docs/voz-personalizada.md](docs/voz-personalizada.md#herramientas).

La traducción usa [translateLocally](https://github.com/XapaJIaMnu/translateLocally)
(MIT) con los [modelos Bergamot](https://github.com/mozilla/firefox-translations-models)
de Mozilla (MPL 2.0), y [llama.cpp](https://github.com/ggml-org/llama.cpp)
(MIT) con Hy-MT2 de Tencent (Apache-2.0). El diccionario usa
[Open English WordNet](https://en-word.net) (CC BY 4.0; Open English Wordnet
is derived from Princeton WordNet by the Open English Wordnet Community) y
[WikDict](https://www.wikdict.com) de Karl Bartel, con datos de Wiktionary
vía DBnary (CC BY-SA 4.0).

Este repositorio contiene únicamente los scripts que orquestan todo eso, con
licencia [Apache 2.0](LICENSE). Las licencias de lo que se descarga al
instalar están en [NOTICE](NOTICE).
