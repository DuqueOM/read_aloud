# Configuración

[English](settings.md) · [Guía de uso](guia.md)

Todo lo ajustable vive en `config/settings.psd1`. Si borras el archivo, el
programa sigue funcionando con estos mismos valores.

Lo más común se cambia sin editar nada, desde el **panel de ajustes**: el
botón de la tuerca del reproductor (ver [Panel de ajustes](#panel-de-ajustes)).
Lo que elijas ahí se guarda en `read_aloud_piper\runtime\ajustes.json` y manda
sobre `settings.psd1`.

Lo que es de tu equipo, como la carpeta de la voz propia (`QwenWorkDir`), va
en `config\settings.local.psd1`: el mismo formato que `settings.psd1`, solo
con las claves que cambian. No se versiona, manda sobre `settings.psd1` y el
botón "Restablecer todo" del panel no lo toca:

```powershell
@{
    QwenWorkDir = 'D:\voces\mi_voz'
}
```

El orden, de menos a más prioridad: los valores por defecto,
`settings.psd1`, `settings.local.psd1` y `ajustes.json`.

Después de cambiar algo en `settings.psd1`, reinicia el proceso residente:
ciérralo desde la consola y la próxima lectura lo vuelve a arrancar con los
ajustes nuevos, o usa "Cerrar Yomika-Voice" del menú Inicio. (Los cambios hechos
en el panel se aplican solos, sin reiniciar.)

```powershell
. .\lib\ReadAloud.Core.ps1
Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
```

`.\read_aloud.ps1 -Stop` no sirve para esto: solo detiene la lectura. Y
arrancar `read_aloud_daemon.ps1` con el proceso abierto tampoco: el nuevo ve
que ya hay uno y se cierra.

## Voces

| Valor | Por defecto | Qué hace |
|---|---|---|
| `Voices` | `@{ es = 'es_MX-claude-high'; en = 'en_US-lessac-high' }` | El modelo de cada idioma, sin la extensión `.onnx`. Un idioma activo que no está aquí usa la voz de `config/idiomas.psd1` |

El archivo debe existir en `read_aloud_piper\voices`. Consulta las opciones en
[idiomas.md](idiomas.md).

Se siguen leyendo `VoiceEs` y `VoiceEn`, los nombres de la 1.5 (por ejemplo,
en un `settings.local.psd1` viejo). Cada archivo manda sobre el anterior
(`settings.psd1`, `settings.local.psd1`, `runtime\ajustes.json`), y dentro de
un mismo archivo `Voices` manda sobre ellos. Ajustes guarda la voz en `Voices`
y, para el español y el inglés, también en `VoiceEs` o `VoiceEn`, con el mismo
valor.

## Idiomas

Ver [el ADR 0018](adr/0018-paquetes-de-idiomas.md).

| Valor | Por defecto | Qué hace |
|---|---|---|
| `Languages` | `@('es', 'en')` | Los idiomas instalados y activos (códigos de dos letras): los que se detectan al leer, se traducen y se buscan en el diccionario. El español, siempre |
| `MainLanguage` | `auto` | El idioma principal: al que se traduce y en el que el diccionario da la traducción. `auto` es el de la aplicación (`Language`); puede ser cualquier idioma activo |
| `SecondLanguage` | `auto` | Al que se traduce un texto que ya está en el idioma principal. `auto` es el inglés, o el español si el principal es el inglés |

`setup.ps1` también cambia `Languages` (en `runtime\ajustes.json`) e instala o
borra lo de cada idioma:

```powershell
.\setup.ps1 -AddLanguage fr       # baja su voz, la mide y, si genera audio, lo agrega (o de, pt, it)
.\setup.ps1 -RemoveLanguage fr    # lo quita y borra sus voces (el español no se quita)
.\setup.ps1 -Languages es,en,fr   # deja exactamente esos e instala la voz de cada uno
.\setup.ps1 -UiLanguage en        # idioma de la interfaz, si no habías elegido otro
```

Sin opciones, `setup.ps1` instala o repara la voz de cada idioma activo. Las
voces tienen sus propias órdenes, explicadas en
[idiomas.md](idiomas.md#las-voces-de-cada-idioma): `-AddQwenVoice` (la de alta
calidad), `-ImportVoice` (un archivo que ya tienes) y `-NewVoice` (desde una
grabación).

### Voz propia con Qwen3-TTS

| Valor | Por defecto | Qué hace |
|---|---|---|
| `EngineEs` | `auto` | Motor del español: `auto`, `piper` o `qwen` |
| `EngineEn` | `auto` | Motor del inglés |
| `BasicVoice` | `auto` | La voz que lee lo que no lee Qwen3-TTS, en español e inglés: `auto` (Kokoro si está instalada y el equipo la genera en menos de la mitad de lo que dura; si no, Piper), `kokoro` o `piper` |
| `Engines` | vacío | Motor de los demás idiomas, por ejemplo `@{ fr = 'qwen' }` |
| `QwenVoices` | vacío | Voz de Qwen de cada idioma, por ejemplo `@{ fr = 'alta-fr' }`; sin ella, la tuya (`voz_app`) |
| `VoiceNames` | vacío | Los nombres que pusiste a las voces |
| `QwenWorkDir` | vacío | Carpeta de trabajo de la voz propia ([voz-personalizada.md](voz-personalizada.md)) |
| `QwenMinVramGB` | `7` | Memoria mínima de la tarjeta NVIDIA para usar Qwen |
| `QwenBatch` | `4` | Frases que se generan juntas |
| `QwenBatchChars` | `320` | Tope de caracteres por grupo, para que unas frases largas no retrasen a las que esperan detrás. `0` = sin tope |
| `QwenBlocks` | `$true` | En español e inglés, genera de corrido las frases de un párrafo, para que el tono no salte de una a otra ([ADR 0021](adr/0021-lectura-por-bloques.md)). Con `$false`, cada frase por su lado, con los dos topes de arriba |
| `QwenIdleMinutes` | `0` | Minutos sin leer tras los que Qwen se cierra; `0` es nunca |
| `QwenLoadWaitSeconds` | `6` | Si se lee mientras Qwen aún carga, espera hasta esos segundos desde que arrancó; después lee con Piper hasta que Qwen esté listo, en vez de quedarse mudo. En los ajustes (Idiomas y voces, opciones avanzadas) es «Si la voz propia aún está cargando»: «Leer con Piper mientras tanto» (6) o «Esperar a la voz propia» (120) |
| `QwenReopen` | `$true` | Volver a cargar Qwen en cuanto la tarjeta queda libre, tras cederla |
| `QwenReopenFreeGB` | `6` | Memoria libre de la tarjeta que hace falta para volver a cargarlo |
| `QwenMinFreeRamMB` | `2400` | RAM libre, en MB, que hace falta para empezar a cargarlo; `0` es sin límite |
| `DeviceProfile` | `'auto'` | Cuánto del equipo se usa: `'auto'`, `'limited'`, `'balanced'` o `'maximum'` (ver [Perfil del equipo](#perfil-del-equipo)) |
| `ReadAhead` | `'auto'` | Cuánto audio se prepara por delante: `'auto'`, `'full'`, `'balanced'`, `'limited'` o `'demand'` (ver [Generación anticipada](#generación-anticipada)) |
| `Performance` | `'rapido'` | `'rapido'` deja la voz cargada; `'ahorro'` la carga al leer y la libera tras `SaverIdleMinutes` (ver [Panel de ajustes](#panel-de-ajustes)) |
| `SaverIdleMinutes` | `5` | En ahorro, minutos sin leer tras los que se libera la voz |

Yomika-Voice lee con Piper en cualquier equipo. Si además tienes una voz propia
entrenada con [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) y una tarjeta
NVIDIA con al menos `QwenMinVramGB` de memoria, `auto` la usa; si falta
cualquiera de las dos cosas, sigue con Piper sin que tengas que cambiar nada.
`piper` fuerza Piper; `qwen` usa la voz que diga `QwenVoices` y, si no se
puede, deja en `daemon.log` por qué. Lo normal es elegir la voz en Ajustes,
Idiomas y voces ([idiomas.md](idiomas.md#las-voces-de-cada-idioma)). Si Qwen falla en medio de una lectura, la frase
se lee con Piper, y si el proceso no responde ni al reabrirlo, el resto de la
sesión también.

Para instalar lo que la voz necesita en un equipo nuevo, con una voz ya
entrenada, basta `voz_personalizada\instalar.ps1 -Trabajo D:\voces\mi_voz
-SoloLectura` y copiar la voz a `modelos\voz_app`. Cómo entrenar una voz, en
[voz-personalizada.md](voz-personalizada.md).

La voz la genera `lib\servidor_qwen.py`, un proceso de Python que habla el
mismo protocolo que Piper y que usa, de la carpeta de trabajo, el entorno
`.venv_qwen`, la cache del modelo base en `modelos\hf` y las voces elegidas
(`modelos\voz_app` o `modelos\voces\<nombre>`, con `ajuste.json`,
`voz.safetensors` y, si está entrenada, `lora.safetensors`). Lo
que pasa dentro queda en `read_aloud_piper\runtime\qwen.log`.

A veces Qwen calla casi un segundo a mitad de frase, más que la pausa entre
dos frases. Por eso cada silencio interno de más de 0,3 s se deja en 0,3 s:
se quita el centro del silencio, sin tocar la voz ni los extremos. El tope es
`--pausa-maxima` en `lib\servidor_qwen.py` (`0` deja el audio como sale). No
está en el panel de ajustes: la pausa que se oye entre frases y entre
párrafos se cambia ahí, con «Pausa entre frases» y «Pausa entre párrafos».

Qwen genera las frases en grupos de hasta `QwenBatch`, y no hay audio de un
grupo hasta que termina entero. El primer grupo de una lectura es de dos
frases y, si juntas suman menos de 150 caracteres, de tres: con el registro de
uso de diez días, un tercer fragmento que no entraba en el primer grupo era
donde el reproductor esperaba más (42 de 51 esperas largas). La lectura empieza
cerca de un segundo más tarde y esas esperas bajan a cerca de la tercera parte. `qwen.log` anota de cada grupo cuántas frases
tenía, cuánto tardó, los segundos de audio que salieron y el factor (tiempo
de generación entre segundos de audio: por encima de 1, el grupo tarda más en
generarse que en sonar). Cuando el reproductor tiene que esperar un audio que
aún no está listo, `daemon.log` lo anota con el fragmento, los segundos, el
motor y el tamaño del grupo, y al terminar o detener la lectura deja un
resumen. Para verlo por día:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\resumen_esperas.ps1 -Dias 3
```

Con más detalle (cada espera unida al grupo que la causó, la carga del
procesador y de la tarjeta, la batería), en el [registro de
eventos](#registro-de-eventos).

Qwen tarda unos 20 s en cargar (hasta un minuto si Windows no tiene sus
librerías en la cache del disco) y ocupa unos 5 GB de la tarjeta y 2.3 GB de
RAM. Para que ninguna lectura espere esa carga, se abre con el proceso
residente y se queda abierto. Se cierra solo cuando otro programa empieza a
usar 1.5 GB más de la tarjeta que cuando cargó, tras un minuto sin leer, y se
vuelve a cargar en cuanto la tarjeta tiene `QwenReopenFreeGB` libres. Si se
cerró por `QwenIdleMinutes`, en cambio, espera a la lectura siguiente. Una
lectura tampoco la abre si quedan menos de 4 GB libres, que es lo que ocupan sus
pesos: se lee con la voz básica hasta que haya sitio.

Tampoco se empieza a cargar con menos de `QwenMinFreeRamMB` de RAM libre: la
carga se lleva hasta 1.4 GB durante unos segundos. El reproductor lo dice, y la
voz se carga sola cuando hay 400 MB más de ese límite. La lectura que ya empezó
con la voz básica sigue con ella hasta el final. Una vez cargada, la voz no se
cierra por falta de RAM. Si Windows no deja leer la RAM libre, tampoco se carga.

Una lectura que ya sonó con tu voz no cambia a otra por su cuenta. Si la voz
falla, falta memoria o la tarjeta está ocupada, suena lo que ya está generado,
el reproductor dice qué espera y ofrece «Seguir con la básica», que continúa en
la misma frase. Detener también vale. Mientras espera, la voz se vuelve a abrir
en cuanto se puede; si falla al cargar, cada intento tarda más en repetirse.

Mientras un paso pesado de la voz personalizada (transcribir, separar,
entrenar) usa la tarjeta, deja su número de proceso en `gpu_ocupada`, en la
carpeta de trabajo. Mientras ese proceso siga vivo, Yomika-Voice lee con Piper y
Qwen se cierra para dejarle la tarjeta entera: compartir los 8 GB hacía
esperar minutos cada frase. Al terminar el paso, la voz de Qwen se vuelve a
cargar sola, en los 30 s siguientes.

En una RTX 5070 de portátil, una frase sola tarda 1.1 veces lo que dura, y
dos juntas 0.54 veces y cuatro juntas 0.34 veces: más rápido que tiempo real.
Por eso las dos primeras frases de cada lectura se generan juntas, y las
siguientes en grupos de hasta `QwenBatch` mientras suenan las anteriores. Con
la primera sola, la segunda llegaba un segundo tarde. Los
valores de abajo, salvo `SentenceSilence`, son solo de Piper.

## Voz y ritmo

| Valor | Por defecto | Qué hace |
|---|---|---|
| `LengthScale` | `1.06` | Velocidad. Más alto es más lento. `1.00` es la velocidad base del modelo |
| `SentenceSilence` | `0.36` | Segundos de silencio después de cada frase |
| `NoiseScale` | `0.667` | Variación de la entonación |
| `NoiseW` | `0.8` | Variación de la duración de cada sonido |

`LengthScale` es el que vas a querer tocar. Para escuchar más rápido, prueba
`0.95`. Para textos densos que quieres seguir con calma, `1.15`.

Los dos valores de ruido son los que trae Piper de fábrica. Bajarlos produce
una voz más plana y predecible; subirlos, más variada y a veces inestable.

### Vigilar que la voz no cambie

Una voz propia de Qwen puede sonar a otra persona durante parte de una frase. Con un archivo `identidad.json` en la carpeta de la voz, el servidor compara cada dos segundos de audio con la referencia. Si una parte baja del umbral, genera esa frase otra vez y se queda con la toma más parecida, con un máximo de dos frases por grupo. Si sigue por debajo, se lee igual, aparece el aviso «Se está usando otra voz» y no se guarda en la caché.

El umbral es de cada voz y no se inventa: `docs/auditoria/T2/identidad_calibrar.py` lo mide con audios de esa voz (con emociones e idiomas distintos) y de otras, en el procesador. No escribe el archivo si las voces se solapan o si la otra mitad de los audios no lo confirma. Sin el archivo, no se vigila nada. Las frases de 1,5 a 2 segundos se miden solo si esa calibración comprueba que el mismo umbral les sirve (`minimo_s` en el archivo). No detecta con seguridad cambios de menos de dos segundos dentro de una frase, ni frases más cortas.

## Fragmentos

`ContinuousAudio` entrega toda la lectura al dispositivo como un solo flujo. Las frases se añaden mientras suena, así que no hay un relevo entre archivos. No recorta muestras: a 1x salen idénticas, y a otra velocidad se conserva el tono. Una pausa detiene el flujo en la muestra exacta; tras diez segundos suelta el dispositivo y al seguir lo abre en el mismo punto. Admite PCM16 mono con cabecera estándar. Una frase con otro formato se abre con el reproductor de archivos, y si el dispositivo falla se sigue con él desde la misma frase. Se elige al arrancar y viene activado; con `$false` se usa siempre el reproductor de archivos.

| Valor | Por defecto | Qué hace |
|---|---|---|
| `MinChunkChars` | `25` | Frases más cortas que esto se juntan con la siguiente |
| `FirstChunkChars` | `70` | Largo máximo del primer fragmento de una lectura. Corto, para que la voz empiece pronto |
| `MaxChunkChars` | `180` | Largo máximo del resto. Una frase más larga se parte en una pausa (`;` `:` coma, raya), nunca en un signo entre dos cifras (`3:30`, `2,5`, `1990–2000`). `0` no parte nada |

El segundo fragmento usa uno y medio de `FirstChunkChars`. El tope crece porque
un fragmento largo retrasa a los que vienen detrás: la voz propia genera por
grupos y cada grupo tarda lo que su frase más larga. Es igual para Piper y para
la voz propia.

Cada frase es un fragmento de audio, y cada fragmento es lo que se resalta en
el panel de texto. Solo las frases muy cortas, como un `OK.` suelto, se juntan
con la siguiente para que no suenen entrecortadas.

Subir el valor agrupa más frases en cada fragmento. El resaltado del panel se
vuelve menos preciso, porque marca el fragmento entero, y la primera palabra
tarda más en sonar, porque el primer fragmento es más largo.

## Pausas entre bloques

El texto se divide en bloques antes de leerlo: títulos, párrafos, filas de
tabla y viñetas. Al final de cada bloque se añade un silencio para que el
cambio se oiga.

| Valor | Por defecto | Dónde se aplica |
|---|---|---|
| `PauseParagraph` | `0.35` | Entre un párrafo y el siguiente |
| `PauseBeforeHeading` | `0.55` | Antes de un título |
| `PauseAfterHeading` | `0.30` | Entre el título y lo que viene debajo |
| `PauseTableRow` | `0.18` | Entre filas de una tabla o viñetas de una lista |

Están en segundos y se suman al silencio normal de fin de frase, que es
`SentenceSilence`. Por eso valores pequeños ya se notan: una fila de tabla
termina con unos seis décimas de silencio en total, y un título llega después
de casi un segundo.

Con `0` se desactiva cada una por separado. Si quieres el comportamiento
anterior, pon las cuatro en `0`.

Para ver qué bloques detecta en un texto concreto, sin escucharlo:

```powershell
.\read_aloud.ps1 -ShowPlan
```

Debajo de cada fragmento aparece la pausa que lo sigue.

## Idioma

| Valor | Por defecto | Qué hace |
|---|---|---|
| `FallbackLanguage` | `'es'` | Idioma que se usa cuando el texto es demasiado corto o ambiguo |

Si trabajas más en inglés que en español, cámbialo a `'en'`.

## Reproductor

| Valor | Por defecto | Qué hace |
|---|---|---|
| `ShowPlayer` | `$true` | Muestra la ventana flotante durante la lectura |
| `PlayerAutoClose` | `$true` | La cierra sola al terminar una lectura |
| `PlayerAutoCloseTranslation` | `$false` | La cierra sola al terminar una traducción (por defecto, el panel queda a la vista) |
| `PlayerOpacity` | `0.75` | Opacidad en reposo, de `0.3` a `1.0` |
| `Language` | `'auto'` | Idioma de la interfaz: `'auto'` (el de Windows), `'es'` o `'en'`. Al cambiarlo desde los ajustes el lector se reinicia solo |
| `Theme` | `'system'` | Tema de color del reproductor y de los ajustes: `'system'` (el de Windows), `'dark'` o `'light'`. Se aplica al instante |
| `Accent` | `'purple'` | Color de acento: `green`, `blue`, `purple`, `pink`, `orange`, `red`, `teal` o `yellow`. Se aplica al instante |
| `SkipSeconds` | `10` | Segundos que saltan los botones y los atajos |
| `PlayerScale` | `1.0` | Tamaño de todo el reproductor, de `0.8` a `1.6` |
| `TextFontSize` | `13` | Tamaño de la letra del panel de texto, de `10` a `22` |
| `PanelOnShow` | `'recordar'` | Panel de texto al aparecer: `'recordar'` (como lo dejaste), `'abierto'` o `'cerrado'` |
| `TranslateMarkOther` | `'always'` | Qué se marca, con el color de acento, en el texto pequeño de una traducción (el original, o la traducción en el modo subtítulos) mientras suena su frase, para distinguir los idiomas de un vistazo: `'always'` (de fábrica desde la 1.5.4) las frases cortas enteras y, en las largas, la parte que corresponde a lo que suena (desde la 1.6.0, con la traducción básica instalada; sin ella, por proporción); `'auto'` solo las frases largas y los trozos que no se pudieron separar; `'never'` nada |
| `ReadTables` | `$false` | Lee también las tablas, los árboles y los diagramas de lo seleccionado. Apagado, se saltan, salvo que casi todo lo seleccionado sea la tabla. De un diagrama copiado de una página se leen sus etiquetas en el sentido de sus flechas, con el texto de cada una y dónde se bifurca o vuelve atrás: «Funciona (Sí: Publicar o No: Corregir)»; si algún texto no se puede ubicar, se lee como se copió, y su código de estilos no se lee nunca. En una tabla, la celda que ocupa varias filas se repite en cada una |
| `HighlightWord` | `$true` | Resalta en el panel, dentro de la frase que suena, la palabra que se está diciendo. Piper y la voz propia no dicen cuándo suena cada palabra: se estima por lo que dura el audio, así que puede ir una palabra por delante o por detrás |

Con `PlayerAutoClose = $false` la barra se queda visible al terminar, y el
botón de reproducir vuelve a leer el mismo texto desde el principio. El
alfiler junto a la X del reproductor cambia el ajuste del modo que se está
viendo: en una lectura, `PlayerAutoClose`; en una traducción,
`PlayerAutoCloseTranslation`. Clavado (con el color de acento) quiere decir
«no cerrar al terminar», y su descripción dice a qué modo se aplica. La
etiqueta de la izquierda del reproductor dice el modo: **Lectura · auto** (o
el idioma forzado, como **Lectura · EN**; con voz de un solo idioma, ese idioma) y **Traducción · auto › ES**: el origen se detecta y el destino es el otro idioma.

La ventana aparece translúcida, con la opacidad de `PlayerOpacity`, para no
tapar del todo lo que tiene detrás. Un clic sobre ella la vuelve opaca
mientras la usas, y un clic en cualquier otra parte la devuelve a la
opacidad de reposo.

La ventana aparece en la esquina inferior derecha de la pantalla y se ancla
por esa esquina: al abrir el panel de texto crece hacia arriba, y la barra de
controles se queda donde estaba.

Se mueve arrastrando la pestaña de arriba, o desde cualquier parte de la
barra que no sea un botón, la barra de posición o el texto, y recuerda dónde
la dejaste. Un doble clic sobre la pestaña o la barra la devuelve a la
esquina. La posición se guarda en `read_aloud_piper\runtime\player.json`.

### Panel de texto

El botón `≡` de la barra despliega el texto que se está leyendo, encima de
los controles. La frase que suena aparece resaltada en azul, lo ya leído se
atenúa y lo pendiente queda en el color normal. El panel se desplaza solo
para mantener la frase actual a la vista, pero únicamente cuando se sale de
la franja visible, así que puedes desplazarte a mano sin que te lo quite.

Un clic sobre cualquier frase salta a ella y sigue leyendo desde ahí, incluso
si estaba en pausa. Arrastrar en cambio selecciona texto, sin saltar, y el
clic derecho sobre la selección ofrece copiarla. También funcionan `Ctrl+C` y
`Ctrl+A`.

El tamaño se cambia como el de cualquier ventana, arrastrando su contorno:
cada lado mueve solo ese lado y deja quieto el opuesto, y cada esquina mueve
los dos lados que la forman. Los lados izquierdo y derecho sirven con el panel
abierto o cerrado; el alto, con el panel abierto. El panel no baja de 80
píxeles de alto y nada se estira más allá del escritorio.

Desde la 1.5.6 el ancho es el de todo el reproductor y se puede angostar (al
100 %, hasta unos 305 píxeles leyendo y 330 al traducir). Los botones
conservan su tamaño y la barra de controles se acomoda: primero se achica la
barra de posición; más angosta pasa a dos filas, arriba la etiqueta del modo,
la posición y el reloj, y abajo los botones; en lo más angosto, copiar la
traducción, subtítulos, ajustes y el alfiler pasan a un menú `...`. El ancho
guardado en versiones anteriores para el panel vale ahora para el reproductor
entero.

El panel recuerda si lo dejaste abierto y el tamaño que le diste. Se muestra el texto original, no el
que se pronuncia: verás `deploy`, aunque la voz diga `diplói`.

### Velocidad de reproducción

El botón de color junto a `+10` muestra la velocidad actual. Un clic despliega
encima, en fila, todas las velocidades: 0.5x, 0.75x, 0.9x, 1x, 1.1x, 1.25x,
1.5x, 1.75x y 2x, con la actual marcada; un clic en una la elige y cierra la
fila. La rueda del ratón sobre el botón la sube o la baja un paso, igual que
`Ctrl+Alt+R` y `Ctrl+Alt+L`.

El cambio es inmediato porque acelera la reproducción del audio ya generado,
sin volver a sintetizar nada. La velocidad elegida se recuerda para las
siguientes lecturas, en el mismo `player.json`.

No es lo mismo que `LengthScale`. Ese ajuste cambia el ritmo con que la voz
genera el audio y requiere reiniciar el proceso residente; el botón actúa
encima de eso. El reloj del reproductor cuenta tiempo del audio, así que a 2x
avanza dos segundos por cada segundo real.

### Panel de ajustes

El botón de la tuerca abre los ajustes que no son de reproducción. Los
cambios se guardan solos en `read_aloud_piper\runtime\ajustes.json`, que manda
sobre `settings.psd1`, y "Restablecer todo" lo borra y vuelve a los de
`settings.psd1`. Desde la 1.5.6 la ventana se esconde sola al perder el foco
(un clic en el reproductor o fuera de la ventana, o pasar a otro programa),
salvo mientras tiene abierto un cuadro suyo; `Esc`, la ✕ y la tuerca siguen
cerrándola.

| Categoría | Ajuste | Cuándo se nota |
|---|---|---|
| Apariencia | Idioma de la aplicación | Reinicia el lector solo (unos segundos) |
| Apariencia | Tema, color de acento, opacidad en reposo, tamaño y ancho del reproductor, letra del texto, panel de texto al aparecer y su alto, resaltar la palabra | Al momento |
| Idiomas y voces | Agregar o quitar un idioma | Al terminar la descarga, con el tamaño a la vista antes de empezar |
| Idiomas y voces | La voz de cada idioma (en su página), preparar la de alta calidad, agregar o crear una voz | En unos segundos (se recargan las voces); preparar la de alta calidad, unos minutos |
| Idiomas y voces | Nombre de cada voz, idioma principal y segundo idioma | Al momento |
| Lectura | Salto de los botones, cerrar al terminar una lectura, idioma de los textos ambiguos, pausa entre párrafos | Al momento o en la próxima lectura |
| Lectura | Pausa entre frases | En unos segundos (se recargan las voces) |
| Traducción | Activarla, calidad, qué hacer si es dudosa y su aviso sonoro, nombres y correcciones, modo subtítulos, marcar en la otra versión, cerrar al terminar una traducción | Al momento o en la próxima traducción |
| Diccionario y Anki | Diccionario en el panel, archivo para Anki | Al momento |
| Pronunciación | Tu diccionario, por idioma y por voz | En la próxima lectura |
| Atajos de teclado | Cada atajo, con "Restablecer atajos" | Al momento |
| Modelos y equipo | Descargas y reparación (abajo) y «Medir este equipo» | Al terminar |
| Modelos y equipo | Perfil del equipo; Máximo pide confirmación | En unos segundos; el traductor, en la próxima traducción |
| Modelos y equipo | Muestra corta: una frase con la voz que leería ahora | Al momento; no cambia nada |
| Modelos y equipo | Rendimiento de la voz propia: rápido o ahorro de recursos, y en ahorro, a los cuántos minutos sin leer se libera; qué hacer si aún está cargando | En unos segundos (se recargan las voces) |
| Modelos y equipo | Prioridad de la tarjeta, volver sola a la voz propia y tras cuántos minutos, modelo del traductor y dónde corre | En la próxima traducción |
| Acerca de | Actualizar solo o solo avisar, buscar actualizaciones, copiar el diagnóstico, la guía y «Reiniciar Yomika-Voice» | Al momento |

Cada fila se ve solo si sirve en ese equipo: sin tarjeta NVIDIA no salen los
ajustes de la tarjeta, y con un solo traductor no se elige modelo. El buscador
de arriba encuentra una opción por su nombre, por su explicación o por
otras palabras con que se la busca, en la página que sea.

### Descargas y reparación

En **Modelos y equipo, Descargas y reparación** está lo que se baja aparte: las
voces básicas, la voz natural sin tarjeta gráfica (Kokoro, 354 MB), la
traducción básica, la Alta (Hy-MT2 1.8B y 7B) y el
diccionario. Cada pieza dice si está en el equipo, cuánto ocupa o cuánto baja, y
de dónde.

- **Descargar** pregunta antes, con el tamaño, el origen y la licencia. Se puede
  cancelar y seguir leyendo mientras baja. Lo nuevo se usa sin reiniciar.
- **Quitar** la manda a la Papelera de reciclaje. La actualización automática no
  la vuelve a bajar. Las voces de un idioma se quitan en su página.
- **Comprobar** revisa lo instalado, archivo por archivo, y vuelve a bajar solo
  lo dañado.
- Lo que el equipo no puede usar sale apagado y con el motivo: la Alta pide 12 GB
  de RAM y AVX2; el 7B, además, una tarjeta NVIDIA de 8 GB.
- Qwen3-TTS no se baja desde aquí: la página dice si está y abre
  [la guía](voz-personalizada.md).

Lo mismo en la consola:

```powershell
.\setup.ps1 -Component high         # solo esa pieza: voices, basic, high, 7b o dictionary
.\setup.ps1 -RemoveComponent high   # a la Papelera (las voces no)
.\setup.ps1 -Repair                 # comprueba todo y baja solo lo dañado
```

Ningún ajuste del panel pide reiniciar el lector. Los de voz van a los procesos
de síntesis: al cambiarlos, el lector cierra esos procesos y abre otros con lo
nuevo (tras 0,7 s sin más cambios, para agrupar varios). Si estaba leyendo, el
fragmento en curso termina y los siguientes salen con la voz nueva; lo demás
(reproductor, atajos, bandeja) no se toca.

#### Perfil del equipo

Decide cuánta memoria, procesador y tarjeta gráfica puede usar Yomika-Voice. No
cambia tus ajustes: los que decide el perfil se ven apagados, y vuelven con
Automático. Ninguno cierra tus programas ni carga lo que no cabe.

| Perfil | Lee con | Traduce con |
|---|---|---|
| Automático | Lo que digan tus ajustes. Con hasta 4,5 GB de RAM o 2 procesadores lógicos, lo más ligero donde no hayas elegido tú | Lo mismo |
| Equipo limitado | Piper | El traductor básico, en el procesador y con poca prioridad |
| Equilibrado | La voz de siempre | Lo mejor que quepa sin cerrar tu voz ni poner dos modelos pesados en la tarjeta |
| Máximo | La voz de siempre, sin liberarla por inactividad | El mejor instalado que quepa; tu voz puede cerrarse mientras traduce. Antes dice cuánta memoria puede ocupar y pide un sí |

Debajo, la nota dice con qué se leería y se traduciría en ese momento y por qué.
Los motivos, en el [ADR 0022](adr/0022-perfiles-del-equipo.md).

#### Generación anticipada

Cuánto audio se prepara por delante de lo que suena, también en pausa. Más
permite saltar sin esperar; menos gasta menos procesador, batería y disco. Un
salto a algo sin preparar pasa delante de todo y siempre se puede volver atrás.

| Modalidad | Por delante |
|---|---|
| Automática | Todo el texto. Con batería o si el audio ocuparía más de 2 GB, unos 15 min; en un equipo limitado, unos 3 min |
| Completa | Todo el texto |
| Equilibrada | Unos 15 min |
| Limitada | Unos 3 min |
| Bajo demanda | Unos 30 s |

Los minutos son de escucha: a 2x se prepara el doble. Siempre queda 1 GB libre en
el disco; si por eso no se puede preparar todo, el reproductor lo dice. Si otro
programa sigue llenándolo, por debajo de 512 MB solo se genera lo que toca oír, y
por debajo de 256 MB la lectura espera y sigue sola cuando vuelve a haber sitio. Los
motivos, en el [ADR 0023](adr/0023-generacion-anticipada.md).

**Rendimiento**, solo con la voz propia de Qwen3-TTS:

| | Rápido (`Performance = 'rapido'`) | Ahorro de recursos (`'ahorro'`) |
|---|---|---|
| Voz cargada | Al arrancar el lector, y otra vez en cuanto la tarjeta queda libre | Con la primera lectura |
| Primera frase | 1 o 2 s | Unos 20 s la primera vez; después, 1 o 2 s mientras siga cargada |
| Sin leer | Ocupa unos 5 GB de la tarjeta y 2.3 GB de RAM, que cede si otro programa los pide | Se libera tras `SaverIdleMinutes` (5 por defecto) sin leer, y no ocupa nada |

## Actualizaciones

| Valor | Por defecto | Qué hace |
|---|---|---|
| `UpdateAuto` | `$true` | Actualizar solo (desde la 1.5.4): al abrir Yomika-Voice, y una vez al día, busca el último release en GitHub; si es posterior, lo prepara en segundo plano y lo aplica cuando no suena nada (ni una traducción a medias, con los ajustes cerrados, tras un minuto sin sonar) |
| `UpdateCheck` | `$true` | Con `UpdateAuto` apagado: una consulta al día que solo avisa con un globo |

Cómo se aplica depende de cómo está instalado:

- **Con el instalador:** baja `Yomika-Voice-Setup-<versión>.exe`, comprueba su
  SHA-256 con el `.sha256` del mismo release y lo corre sin ventanas
  (`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /AUTOACTUALIZAR=1`), con las
  tareas que elegiste la vez anterior. El instalador cierra Yomika-Voice, lo
  actualiza y lo vuelve a abrir.
- **En una copia del repositorio** (la carpeta tiene `.git`): no corre el
  instalador, que dejaría una segunda instalación en otra carpeta. Hace
  `git fetch` y avanza `main` con `--ff-only`, solo si la copia está en
  `main`, sin cambios en archivos del repositorio y sin commits propios; si
  no, lo dice en `daemon.log` y no toca nada. Después se reinicia.

«Descargar e instalar», en Acerca de, hace lo mismo pero sin esperar: se aplica
en cuanto está lista, aunque algo esté sonando, y al volver Yomika-Voice abre
Acerca de con la versión nueva. Si «Actualizar solo» ya la había bajado,
«Buscar actualizaciones» lo dice y ofrece «Reiniciar ahora».

Al arrancar con una versión distinta de la anterior, un globo lo dice (la
versión queda en `runtime\actualizaciones.json`). Si algo falla (sin
internet, una suma que no coincide), se vuelve a intentar a las 6 horas y la
lectura sigue con la versión que había. El instalador se corre como mucho dos
veces para una misma versión: si después Yomika-Voice sigue en la anterior (un
archivo en uso, un corte de luz), deja de insistir y solo avisa, como con
«Actualizar solo» apagado. «Descargar e instalar» abre entonces el asistente
del instalador.

Si falta Visual C++, el instalador sin ventanas no cambia nada: el permiso de
administrador saldría donde nadie lo ve. «Actualizar solo» entonces solo avisa,
y «Descargar e instalar» abre el asistente, que sí lo pide. Códigos de salida
del instalador, para quien lo corra con `/VERYSILENT`:

| Código | Significado |
|---|---|
| 0 | Todo instalado |
| 7 | Falta Visual C++ (o Windows no dejó empezar): no se cambió nada |
| 101 | Los archivos están, pero no hay voz que funcione. El motivo, en `runtime\setup.log` |
| 102 | Lee, pero falta algo de la traducción, del diccionario o de Kokoro |

La suma SHA-256 asegura que el instalador es el del release, sin cambios en
el camino; no lo firma nadie (el instalador no tiene firma de código). Si
prefieres revisar cada versión antes de instalarla, apaga «Actualizar solo».

## Limpieza

| Valor | Por defecto | Qué hace |
|---|---|---|
| `MaxTmpAgeHours` | `6` | Horas que se conservan los WAV temporales |

El borrado ocurre al arrancar el proceso residente, es decir, normalmente una
vez al día cuando inicias sesión.

## Audio guardado

Releer un texto, o una parte, no genera otra vez el audio: cada frase se guarda
en `read_aloud_piper\tmp\cache` unos minutos desde su último uso, y una lectura
nueva copia el de las frases que ya tiene. Con la voz propia, 500 palabras son
de 1 a 2 minutos de tarjeta gráfica que así no se repiten. La clave es el motor,
la voz, el idioma, el texto y los ajustes que cambian el sonido (velocidad,
variación y silencio final), así que cambiar uno de ellos genera audio nuevo.
Las traducciones se guardan los mismos minutos, pero en la memoria del proceso
residente: el texto no se escribe en el disco.

| Valor | Por defecto | Qué hace |
|---|---|---|
| `AudioCacheMinutes` | `10` | Minutos que se conserva cada frase, y cada traducción, desde su último uso. `0` lo desactiva |
| `AudioCacheMB` | `300` | Tope de espacio del audio guardado; al pasarlo se borra lo usado hace más tiempo |

`daemon.log` dice en cada lectura cuántas frases tenían audio guardado.

## Traducción

Los ajustes de la traducción rápida (`Translate`, `TranslateQuality`,
`TranslateReview`, `TranslateReviewSound`, `TranslateGlossary`,
`TranslatePriority`, `TranslateAutoReturn`, `TranslateReturnMinutes`,
`TranslateSubtitles`, `TranslateModel`, `TranslateDevice`,
`TranslateIdleMinutes`) están en [traduccion.md](traduccion.md#ajustes). Se
cambian también en el panel de ajustes, sección **Traducción**, que solo
muestra lo que el equipo puede usar.

## Diccionario

| Valor | Por defecto | Qué hace |
|---|---|---|
| `DictionaryPanel` | `$true` | Ctrl+clic, o clic derecho y «Buscar», en una palabra del panel de texto abre el diccionario, si está instalado |
| `DictionaryAnkiFile` | vacío | El archivo donde «Guardar» agrega las palabras para Anki. Vacío es `Documentos\Yomika-Voice\palabras_anki.csv` |
| `DictionaryShow` | `'both'` | Al leer sin traducir, lo que sale arriba en la ventana de la palabra: la definición y la traducción (`'both'`), solo la definición (`'definition'`) o solo la traducción (`'translation'`). Con una traducción en el panel salen siempre las dos |
| `DictionaryOwnLanguage` | `$true` | Las palabras en español, con su definición en español (Wikcionario). Con `$false`, la de su traducción al inglés |

Se cambian también en Ajustes, **Traducción**. Cómo se usa, en
[traduccion.md](traduccion.md#el-diccionario-del-panel).

## Registro de eventos

| Valor | Por defecto | Qué hace |
|---|---|---|
| `EventLog` | `$true` | Escribir el registro de eventos |
| `EventLogText` | `$false` | Guardar también las palabras de cada frase |
| `EventLogMonths` | `12` | Meses que se conservan; `0`, todos |

El proceso residente anota lo que pasa en cada lectura en
`read_aloud_piper\runtime\eventos_AAAA-MM.jsonl`, un archivo por mes con una
línea JSON por evento. Sirve para ver, con datos y no de memoria, dónde y por
qué hay pausas, cómo rinde cada voz y qué controles se usan. No sale de tu
equipo: Yomika-Voice no lo manda a ningún sitio. Un mes de uso diario ocupa unos
pocos MB.

De cada frase se guardan sus rasgos (caracteres, palabras, cifras, siglas y
comas), no sus palabras: lo que lees puede ser privado. Con `EventLogText =
$true` se guarda también el texto (`texto`, y en `dicho` lo que recibe la voz
si el diccionario lo cambió). Enciéndelo unos días cuando quieras ver qué frase
exacta causó una espera o sonó mal, y apágalo después. El texto de una
traducción no se escribe nunca: solo vive en la memoria del proceso residente.

Cada línea empieza por la hora (`t`, con milisegundos y zona) y el tipo
(`tipo`). `ms` son los milisegundos desde que llegó la orden de esa lectura.
Las lecturas se numeran desde 1 cada vez que arranca el lector, y cada
arranque escribe un `inicio`: para unir eventos, cuenta los `inicio` que van.

| Tipo | Cuándo | Campos principales |
|---|---|---|
| `inicio` | Al arrancar el lector | `version`, `motores`, `rendimiento`, `qwen_lote`, `energia` |
| `lectura` | Cuando el texto entero está partido en fragmentos: enseguida en uno corto, mientras ya suena en uno largo | `lectura`, `via` (`atajo`, `tuberia` o `ajustes`), `traduccion`, `idioma`, `idiomas`, `fragmentos`, `guardados` (frases con audio guardado), `estimado_s`, `plan_ms`, `primer_lote_ms`, `ventana_ms`, `plan_completo`, `anticipada` (la modalidad que valía), `qwen_listo`, `velocidad`, rasgos del texto, `energia` |
| `fragmento` | Al llegar el audio de una frase | `i`, `motor` (`guardado` si se copió del audio guardado), `grupo`, `audio_s` frente a `estimado_s`, `margen_s` (audio que quedaba antes de necesitarla; 0 si se la esperaba, negativo si quedó atrás tras un salto), `cambiado`, rasgos del texto |
| `grupo` | Al terminar de generar un grupo | `grupo`, `ms` (cuándo se mandó), `motor` y `pedido`, `motivo` (por qué Piper en vez de Qwen: `qwen_cargando`, `tarjeta_ocupada`, `tarjeta_llena`, `ram_justa`, `cedida_al_traductor`, `qwen_fallo`, `elegida`), `tamano`, `tope`, `salto`, `espera_motor_ms`, `gen_ms`, `descartado` (su lectura ya se había reemplazado), `cancelado` (se soltó a medias porque ya no hacía falta), `servidor`, `energia` |
| `espera` | Al llegar el audio que se esperaba, o al cortarse la espera | `i`, `clase` (`arranque`, `frase`, `salto`, o `traduccion` y `plan` si se esperaba más texto), `s`, `cortada`, `motor`, `grupo`, `tamano` |
| `accion` | Pausa, sigue, salto, velocidad, panel | `accion`, `via` (`raton`, `atajo`, `tuberia`), `posicion_s`; en un salto, `origen` (`atras`, `adelante`, `barra`, `texto`, `frase_anterior`, `frase_siguiente`, `inicio`), `hasta_s` y `listo` |
| `fin` | Al terminar, detener, reemplazar o cerrar | `motivo`, `posicion_s`, `total_s`, `listos`, `esperas`, `espera_max_s`, `arranque_s`, `primer_avance_ms`, `saltos`, `velocidad`, `salida` (`continua` o `wpf`), `reaperturas` (veces que hubo que abrir otra vez el dispositivo) |
| `traduccion` | Al terminar o fallar una traducción | `origen`, `destino`, `traductor`, `practica`, `bloques`, `fragmentos`, `guardados`, `caracteres`, `ok`, `error` |
| `error` | Un error no controlado de la ventana | `donde`, `mensaje` |

En una lectura normal, `primer_lote_ms` indica cuándo salieron los primeros fragmentos hacia el sintetizador (vacío si todos tenían audio guardado), `ventana_ms` cuándo quedó a la vista el reproductor y `plan_ms` cuándo quedó partido el texto entero. `plan_completo` es falso si la lectura se detuvo antes; entonces las cuentas son las de lo que se llegó a preparar. `arranque_s` mide la espera del primer fragmento y excluye el tiempo en pausa. `primer_avance_ms` mide el tiempo desde la orden hasta el primer avance observado en el reloj del reproductor activo, con la precisión del refresco de la interfaz. Se deja vacío si antes se pausa, se salta, se pide una decisión o no se llega a observar avance en la primera frase. El reloj puede avanzar durante un silencio del archivo. Para medir el primer sonido hace falta observar la señal del dispositivo.

`energia` dice si el equipo estaba enchufado (`ac`) o con batería, el
porcentaje de la batería y el modo de energía de Windows (`eficiencia`,
`equilibrado` o `rendimiento`). `servidor` son las medidas que devuelve el
servidor de Qwen de cada grupo: `s` (lo que tardó), `audio_s`, `factor`,
`repetidas` (frases que hubo que generar otra vez), `recorte_s` (silencio
quitado con `--pausa-maxima`), `cpu_pct` (procesador ocupado mientras
generaba), `otros_gb` (memoria de la tarjeta que usaban otros programas) y
`tarjeta`: una muestra de `nvidia-smi` con el uso, la temperatura, el reloj
(`mhz`), el consumo y el estado de energía. Un grupo lento con la tarjeta a
pocos MHz apunta a la energía del portátil; con `otros_gb` alto, a otro
programa en la tarjeta; con el procesador lleno, a otra cosa que corría a la
vez.

Para el resumen por día, cada espera con su grupo y lo que dice la regla de
las esperas (PR #8):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\resumen_eventos.ps1 -Dias 3 -Esperas
```

Y para trabajar con los eventos en PowerShell:

```powershell
$eventos = Get-Content read_aloud_piper\runtime\eventos_2026-11.jsonl -Encoding UTF8 | ConvertFrom-Json
$eventos | Where-Object tipo -eq 'espera' | Format-Table t, lectura, i, clase, s, motor, grupo
```

## Atajos de teclado

Los atajos los registra el proceso residente; no hace falta instalar nada
más. Lo normal es cambiarlos en los ajustes (el icono de la bandeja o la
tuerca del reproductor), sección **Atajos de teclado**: haz clic en uno y pulsa
la combinación nueva (`Esc` cancela, `Supr` lo desactiva). Se aplica al
momento, avisa si la combinación ya la usa otra acción, Windows o otro
programa, y **Restablecer atajos** vuelve a los de fábrica. Quedan guardados
en `ajustes.json`; los valores de fábrica son estos y también se pueden poner
en `config/settings.psd1` o `settings.local.psd1`:

| Ajuste | Por defecto | Acción |
|---|---|---|
| `HotkeyRead` | `Ctrl+Alt+V` | Leer lo seleccionado |
| `HotkeyStop` | `Ctrl+Alt+X` | Detener |
| `HotkeyToggle` | `Ctrl+Alt+P` | Pausar o continuar |
| `HotkeyBack` | `Ctrl+Alt+,` | Retroceder `SkipSeconds` |
| `HotkeyForward` | `Ctrl+Alt+.` | Avanzar `SkipSeconds` |
| `HotkeyFaster` | `Ctrl+Alt+R` | Subir la velocidad (rápido) |
| `HotkeySlower` | `Ctrl+Alt+L` | Bajar la velocidad (lento) |
| `HotkeyTranslate` | `Ctrl+Alt+T` | Traducir lo seleccionado ([traduccion.md](traduccion.md)) |

Todos son `Ctrl+Alt` y una tecla. En los teclados en español `Ctrl+Alt` es
`AltGr`: un atajo `Ctrl+Alt` que con `AltGr` escribe un carácter en alguna de
las distribuciones de teclado instaladas (`Q` es la `@` del teclado
latinoamericano; las cifras y la `E`, símbolos en el de España) no se activa,
para no quitarte ese carácter en todos los programas. Los ajustes lo marcan
con `!` y dicen qué carácter escribe.

Quien instaló entre la 1.2.0 y la 1.3.5 conserva en `config/settings.psd1` los
atajos de entonces (`Ctrl+Shift+...`), porque el instalador no reemplaza ese
archivo. Desde la 1.5.10, un valor de `settings.psd1` exactamente igual al
viejo de fábrica de esa misma acción se lee como el de la tabla, sin tocar el
archivo, y `daemon.log` anota cuáles cambiaron. Cualquier otro valor se
respeta; si el atajo nuevo ya lo usa otra acción, se deja el viejo. Para seguir
con uno de los viejos, ponlo en los ajustes (o en `settings.local.psd1`): los
dos mandan.

| Acción | Antes | Ahora |
|---|---|---|
| Detener | `Ctrl+Shift+Q` | `Ctrl+Alt+X` |
| Pausar o continuar | `Ctrl+Shift+Space` | `Ctrl+Alt+P` |
| Retroceder / avanzar | `Ctrl+Shift+,` / `Ctrl+Shift+.` | `Ctrl+Alt+,` / `Ctrl+Alt+.` |
| Subir / bajar la velocidad | `Ctrl+Shift+]` / `Ctrl+Shift+[` | `Ctrl+Alt+R` / `Ctrl+Alt+L` |

Para leer no hace falta copiar: el atajo copia lo seleccionado por su cuenta
(espera a que sueltes las teclas, manda `Ctrl+C` y deja el portapapeles como
estaba).

El formato son los modificadores y la tecla unidos con `+`: `Ctrl+Alt+R`,
`Win+Shift+F9`. Modificadores: `Ctrl`, `Alt`, `Shift`, `Win`. Teclas: letras,
cifras, `F1` a `F24`, `Space`, `Enter`, flechas, `Home`, `End`, `PageUp`,
`PageDown`, coma, punto, `[` `]`, y las multimedia (`MediaPlayPause`,
`MediaNext`, `MediaPrevious`, `MediaStop`), que pueden ir solas. Un valor
vacío (`''`) desactiva el atajo. Reinicia el proceso residente para que los
cambios surtan efecto.

Lo que conviene saber al elegirlos:

- `Ctrl+Shift+V` no se usa porque muchos programas lo tienen para pegar sin
  formato. Leer es `Ctrl+Alt+V`, que se siente como pegar.
- `Ctrl+Shift+flechas` es la selección por palabras de Windows; se rechaza,
  igual que `Ctrl+Alt+Supr` y similares.
- En teclados en español, `Ctrl+Alt` equivale a `AltGr`: evita combinarlo con
  letras que escriben un símbolo (`Q` es `@`).
- Si otro programa ya tiene un atajo, Yomika-Voice no puede quitárselo: lo avisa
  con un globo en la bandeja y lo anota en `daemon.log`.

## Órdenes disponibles

Si quieres controlar el lector desde otro programa, escribe una línea JSON en
`\\.\pipe\read_aloud_pipe`:

| Orden | Efecto |
|---|---|
| `{"cmd":"speak","text":"...","lang":"Auto"}` | Lee ese texto |
| `{"cmd":"stop"}` | Detiene y esconde el reproductor |
| `{"cmd":"toggle"}` | Pausa o continúa |
| `{"cmd":"back"}` | Retrocede (`SkipSeconds`) |
| `{"cmd":"forward"}` | Avanza (`SkipSeconds`) |
| `{"cmd":"louder"}` | Sube el volumen un paso (5 %) |
| `{"cmd":"quieter"}` | Baja el volumen un paso (5 %) |
| `{"cmd":"prev"}` | Frase anterior; con más de 2 s de la actual, vuelve primero a su comienzo |
| `{"cmd":"next"}` | Frase siguiente |
| `{"cmd":"faster"}` | Sube la velocidad un paso |
| `{"cmd":"panel"}` | Muestra u oculta el panel de texto |
| `{"cmd":"settings"}` | Abre los ajustes |
| `{"cmd":"slower"}` | Baja la velocidad un paso |
| `{"cmd":"ping"}` | No hace nada, sirve para probar la conexión |
| `{"cmd":"translate-read","text":"..."}` | Traduce ese texto (al idioma principal o, si ya está en él, al segundo), abre el panel y lee la traducción |
| `{"cmd":"translate","text":"..."}` | Traduce y deja el resultado en `daemon.log`, sin leer (para probar; acepta `quality`, `priority`, `model` y `where`) |
| `{"cmd":"translate-voice"}` | Devuelve la tarjeta gráfica a la voz propia |
| `{"cmd":"translate-unload"}` | Cierra los traductores |
| `{"cmd":"measure"}` | Mide los traductores de este equipo ([traduccion.md](traduccion.md#medir-este-equipo)) |
| `{"cmd":"quit"}` | Cierra el proceso residente |

`lang` acepta `Auto`, `Spanish`, `English` o el código de un idioma instalado
(`fr`, `de`, `pt`, `it`).

La tubería es de una sola dirección: el proceso residente lee pero nunca
responde. Saber si está vivo consiste en abrir la tubería, porque solo existe
mientras él escucha. Abre con `GENERIC_WRITE` y `OPEN_EXISTING`, escribe la
línea terminada en salto de línea y cierra.
