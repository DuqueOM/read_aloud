# Traducción rápida

[English](translation.md) · [Guía de uso](guia.md)

Selecciona un texto en inglés o en español y pulsa **Ctrl+Alt+T**: Yomika-Voice
lo traduce al otro idioma, abre el panel con la traducción en grande y el
original en pequeño debajo, párrafo por párrafo, y lo lee con la voz del idioma
de destino. Todo corre en tu equipo: sin conexión, sin cuentas y sin enviar el
texto a ningún servidor.

Con más idiomas instalados (francés, alemán, portugués o italiano; ver
[idiomas.md](idiomas.md#más-idiomas-demo)), un texto se traduce al idioma
principal, y uno que ya está en el principal, al segundo. Los dos se eligen en
Ajustes, Idiomas y voces.

La primera frase suena enseguida y el panel se llena a medida que llegan los
párrafos siguientes. Un clic en una frase sigue leyendo desde ahí, igual que en
una lectura normal.

El diseño, las mediciones y las alternativas descartadas están en el
[ADR 0016](adr/0016-traduccion-local.md).

## Cómo se usa

| Qué | Cómo |
|---|---|
| Traducir lo seleccionado | `Ctrl+Alt+T` (se cambia en Ajustes, Atajos de teclado) |
| Traducir lo que se está leyendo | El botón de idioma del reproductor, junto a `≡` |
| Copiar la traducción | El botón de copiar del reproductor, mientras se lee una traducción |
| Desde la consola | `.\read_aloud.ps1 -Translate` traduce el portapapeles |

La etiqueta del modo del reproductor dice **Traducción · auto › ES** (o
**auto › EN**) mientras se lee una traducción: el idioma de origen se detecta,
y el de destino es el otro. En una lectura dice **Lectura · auto** (o el
idioma, si solo hay voz de uno). Al terminar, el reproductor no se cierra solo, para que puedas leer
el panel con calma, salvo que actives «Cerrar el reproductor al terminar una
traducción» (en Ajustes, o con el alfiler junto a la X mientras se ve una
traducción: clavado es «no cerrar al terminar»).

En el panel, cada frase va con la otra versión justo debajo, en pequeño: la
traducción que se oye arriba, resaltada en azul, y su frase original debajo.
Así se siguen los dos textos frase por frase (desde la 1.5.1;
antes iba el párrafo traducido entero arriba y el original entero abajo). La
traducción no cambia por eso: a Bergamot se le pide frase por frase, como
traduce de todos modos, y cada frase siempre tiene la suya; a Hy-MT2 se le
sigue pidiendo el párrafo entero, que le da el contexto (de quién habla un
pronombre, el género de un adjetivo), y su traducción se parte en frases. Si
Hy-MT2 junta o parte frases y no salen las mismas, ese trozo va entero con sus
frases originales debajo.

Una frase que no tiene puntos (un texto escrito de corrido, con comas) es una
sola frase: va entera, con la suya debajo, aunque ocupe varias líneas. Para no
perderse en esas, el texto pequeño marca con el color de acento la parte que
va con lo que suena: sus frases, o sus trozos entre comas si es una sola.

Desde la 1.6.0 esa marca es exacta. Bergamot traduce cada trozo marcado y dice
dónde quedó en la traducción, aunque cambie el orden de las palabras; con
Hy-MT2, que no lo dice, se toma la señal de Bergamot y se pasa a su traducción
comparando las palabras (muy cerca, pero no siempre al pie de la letra). Se
calcula después de enviar cada parte, así que la lectura no espera: unos 35 ms
por frase, y unos 0,4 s entre dos idiomas que pasan por el inglés. Sin Bergamot
instalado para esos idiomas, la marca es por proporción, como antes.

Desde la 1.5.4, de fábrica, también se marcan las
frases cortas, enteras: así se distingue cada idioma de un vistazo. Se cambia en
Ajustes, Traducción, «Marcar en la otra versión lo que se lee»: Siempre (de
fábrica), Automático (solo las largas y los trozos sin separar) o Nunca.

**Modo subtítulos** (Ajustes, Traducción, o el botón de subtítulos del
reproductor mientras se lee una traducción): lee el original con la voz de su
idioma y pone la traducción debajo de cada frase, resaltada al mismo tiempo.
Sirve en las dos direcciones: un texto en inglés se oye en inglés con el
español debajo, y uno en español, al revés. Con el botón, la lectura sigue en
la frase en que iba, en el otro modo; las frases de antes quedan a la vista,
ya leídas, y lo ya traducido no se vuelve a traducir. Reemplaza al «modo
práctica» de la 1.4, que solo servía con textos en inglés: si lo tenías
activo, sigue activo.

La palabra que se está diciendo se resalta un poco más dentro de su frase
(Ajustes, Apariencia, «Resaltar la palabra que se lee»), también en una
lectura normal. Piper y la voz propia no dicen cuándo suena cada palabra: se
estima por lo que dura el audio de la frase, así que puede ir una palabra por
delante o por detrás. La palabra equivalente del otro idioma no se marca: los
traductores no dicen qué palabra corresponde a cuál.

## Los dos niveles

| Nivel | Motor | Descarga | Cuándo |
|---|---|---|---|
| Básico | [Bergamot](https://browser.mt/) de Mozilla, con [translateLocally](https://github.com/XapaJIaMnu/translateLocally) | 112 MB | En cualquier equipo. Traduce al instante, pero literal: los modismos salen palabra por palabra. |
| Alto | [Hy-MT2 1.8B](https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF) de Tencent, con [llama.cpp](https://github.com/ggml-org/llama.cpp) | 1,17 GB | Con 12 GB de RAM y un procesador con AVX2. Mucho más natural. |
| Alto, en la tarjeta | [Hy-MT2 7B](https://huggingface.co/tencent/Hy-MT2-7B-GGUF) | 4,6 GB más | Con una tarjeta gráfica de 8 GB o más. La mejor calidad. |

Con la calidad **Automática** (la de fábrica), Yomika-Voice elige en cada
traducción lo mejor que cabe en la memoria en ese momento. Si un traductor no
cabe, usa el siguiente más ligero y lo anota en
`read_aloud_piper\runtime\daemon.log`.

Las notas de calidad, de dos jueces automáticos a ciegas sobre 20 textos: Hy-MT2
7B 4,28 y 4,58; Hy-MT2 1.8B 3,49 y 3,54; Bergamot 2,41 y 2,50 (de 5). Son de
español e inglés. En los idiomas demo, con otros textos y también con dos jueces
automáticos: en francés, el sentido más flojo fue de español a francés
(Bergamot 2,51; 1.8B 3,22; 7B 4,43); la media de alemán, portugués e italiano,
con frases más fáciles, fue 3,88, 4,26 y 4,74. Ningún hablante de esos idiomas
las ha revisado.

## Cuando una traducción es dudosa

Antes de leer una traducción, Yomika-Voice la compara con el original. Mira los
valores, no cómo están escritos: «1,200» y «1.200», «8 billion» y «8 mil
millones», o «21st century» y «siglo XXI» son lo mismo.

| Qué encuentra | Qué pasa |
|---|---|
| Una cifra, unidad o nombre que cambió, una negación perdida, una parte que falta o texto sin traducir | No se lee. El traductor Alto lo intenta otra vez, frase por frase; si sigue mal, se lee el original, con un aviso |
| Las mismas cifras en otro orden, o un término tuyo sin usar | Depende de «Si la traducción es dudosa», abajo |
| Un signo que falta, como el «¿» del principio | Se lee, con un aviso |

**Ajustes, Traducción, Si la traducción es dudosa:**

- **Mejor traducción con aviso** (de fábrica): lee la traducción y te dice que
  revises esa frase.
- **Original con aviso:** lee el original de esa parte.
- **Pausar y preguntar:** se detiene y eliges tú, también cuando la traducción no
  se leería.

En el modo subtítulos lo que se oye es el original, así que un subtítulo dudoso
se esconde.

**Aviso sonoro de traducción dudosa** añade un sonido corto al aviso. Viene
apagado.

Esto detecta descuidos que se pueden comparar, no cualquier error. Una frase
fluida con el sentido cambiado puede pasar. Cuando importe, mira el original,
justo debajo.

## Nombres y correcciones

En **Ajustes, Traducción, Nombres y correcciones** se escribe uno por línea,
hasta 32 líneas de 100 caracteres:

```
Yomika-Voice
pull request = solicitud de cambios
```

- Un **nombre** solo no se traduce. Cuentan las mayúsculas.
- **Término = traducción** hace que el traductor use tu forma de decirlo. Sirve
  en las dos direcciones entre tu idioma principal y el otro. Yomika-Voice
  reconoce por las palabras qué lado es de cada idioma; si no puede, toma la
  traducción como de tu idioma principal.

Pulsa **Guardar**. Vale desde la próxima lectura. Para deshacer una corrección,
quita su línea y guarda, o pulsa **Deshacer** para volver a la lista anterior. La
lista se queda en este equipo.

La calidad Alta recibe los términos con el texto y los ajusta a la frase. La
Básica los pone en lugar de su palabra, así que lo que los rodea no siempre
concuerda.

## La voz propia y la tarjeta gráfica

La [voz propia](voz-personalizada.md) ocupa unos 5 GB de una tarjeta de 8 GB,
así que no cabe con el traductor grande. Si tienes los dos, los ajustes muestran
la **prioridad de la tarjeta gráfica**:

- **Voz propia:** la voz se queda. Se traduce con lo que quepa a su lado (en
  una RTX de 8 GB, Hy-MT2 1.8B en el procesador).
- **Traductor:** la voz propia cede la tarjeta al traductor grande y se lee con
  Piper. Cambiar tarda unos 5 s.
- **Automática:** elige la combinación más equilibrada entre la calidad de la
  traducción y la de la voz, el tiempo hasta el primer sonido y cuánto se frena
  la voz.

**Volver sola a la voz propia** (activada de fábrica): si la voz cedió la
tarjeta, vuelve tras unos minutos sin traducir (15 de fábrica). Nunca a mitad de
una lectura. El reproductor lo avisa, con un botón **Volver ahora**, y el icono
de la bandeja tiene **Volver a la voz propia** mientras tanto. Volver tarda de
18 s a un minuto, según lo fría que esté la caché del disco; mientras tanto se
lee con Piper.

## Medir este equipo

El botón **Medir este equipo** de los ajustes (o `.\read_aloud.ps1
-MeasureDevice`, o la tarea del instalador) mide primero las voces de Piper
elegidas (cuánto tardan frente a lo que dura su audio, en
`read_aloud_piper\runtime\voces_equipo.json`; ver «En un equipo lento» en
[idiomas.md](idiomas.md)) y después cuánto tarda cada traductor que cabe en tu
equipo en traducir una frase, y lo guarda en
`read_aloud_piper\runtime\perfil_equipo.json`. Automática usa esas cifras en vez
de las de un equipo de referencia, también el primer sonido de Piper medido.
Tarda unos segundos por voz y por traductor y no hace ceder la voz propia.

## Instalación

El instalador muestra la traducción en la página de tareas, con el tamaño y la
licencia de cada parte: la básica marcada, la alta marcada si el equipo puede
usarla (si no, desmarcada y con la razón) y el 7B ofrecido si hay una tarjeta
NVIDIA de 8 GB o más.

Desde el repositorio:

```powershell
.\setup.ps1                     # la básica (y repara lo que ya estuviera)
.\setup.ps1 -TranslationHigh    # también Hy-MT2 1.8B y llama.cpp
.\setup.ps1 -Translation7B      # también Hy-MT2 7B
.\setup.ps1 -SkipTranslation    # sin traducción
.\setup.ps1 -OnlyTranslation -TranslationHigh   # solo la traducción
```

La básica de cada idioma que agregas (unos 52 MB) se instala con él, si la de
español e inglés está instalada. Hy-MT2 sirve para todos sin bajar nada más.

Todo se baja de su origen y se comprueba con sha256 antes de usarlo (la lista
está en [config/traduccion.psd1](../config/traduccion.psd1)); lo que no coincide
no se instala. Con `-LocalSource C:\carpeta`, setup toma los archivos de esa
carpeta (con su nombre original) en vez de bajarlos, para instalar sin
conexión. En Ajustes, Modelos y equipo, **Descargas y reparación**, cada
traductor se baja, se quita o se repara por separado; el acceso directo
**Instalar o reparar las voces** del menú Inicio también los instala.

Todo queda en `read_aloud_piper\traduccion`:

```
traduccion\
  translateLocally\translateLocally.exe
  translateLocally\models\en-es-base-memory\   (y es-en-base-memory)
  llama\llama-server.exe                        (la versión Vulkan de llama.cpp)
  modelos\Hy-MT2-1.8B-Q4_K_M.gguf               (y Hy-MT2-7B-Q4_K_M.gguf)
```

### El diccionario del panel

**Usarlo:** Ctrl+clic en una palabra del panel de texto, o clic derecho y
«Buscar «palabra»» (en inglés, si la palabra es parte de una frase hecha, el
menú la nombra al instante: «Buscar «give up»»). Con 2 a 6 palabras seleccionadas en una línea, el clic
derecho dentro de la selección busca la frase entera («Buscar «give up»»). El
clic normal sigue leyendo desde esa frase. Se abre una ventana pequeña encima
del reproductor con:

- el título (la palabra o, si forma parte de una frase hecha, la frase; ver
  abajo), su pronunciación (IPA), «Escuchar» y sus formas irregulares;
- **En esta frase:** la traducción de la palabra que sale en la traducción de
  esa frase, y debajo de dónde sale esa frase traducida. Es una sola fuente
  para toda la ventana (1.5.10): la traducción de esa frase que ya se ve en el
  panel, sea del traductor que sea («Frase traducida por Hy-MT2 7B»); si la
  palabra está en la traducción, el original de esa frase («Texto original de
  la frase»); y sin panel de traducción, la traducción con Bergamot, el
  traductor básico («Frase traducida por Bergamot»). Si ninguna traducción
  de la palabra sale en la frase, el título pasa a ser **Primer significado
  del diccionario**: no depende de la frase;
- **Definiciones:** hasta tres, en el idioma de la palabra: de WordNet en
  inglés y, desde la 1.8.0, del Wikcionario en español, con sus sinónimos. Si
  una palabra en español no está en el Wikcionario, sale la definición de su
  traducción al inglés. Al leer sin traducir, las definiciones van arriba y la
  traducción debajo; se puede dejar solo una de las dos en Ajustes,
  Diccionario y Anki (`DictionaryShow`). La primera es la más común, no
  siempre la de esa frase. Con un solo significado, cuando la traducción de
  arriba no sale de la frase, o la definición no es la de esa traducción, se
  titula **Primera definición del diccionario**: puede ser de otro sentido;
- «Escuchar» (con la voz de Piper de su idioma; si se estaba leyendo, la
  lectura se pausa y sigue después), «Guardar» (una fila en
  `Documentos\Yomika-Voice\palabras_anki.csv`: palabra, frase, traducción,
  definición y fecha; un clic en otro significado lo elige para guardarlo,
  y otro clic lo suelta; con las líneas de cabecera que Anki lee al importar; no
  repite la misma palabra con la misma frase) y, si está Hy-MT2 7B con una
  tarjeta NVIDIA, «Explicar en esta frase»;
- **Más significados:** los demás sentidos por categoría, con un «Escuchar»
  en cada traducción, las definiciones con un ejemplo y sus sinónimos y las
  fuentes con su licencia. Desde la 1.6.0, debajo de cada definición (también
  la de arriba) y de cada ejemplo va su traducción con Bergamot: son
  automáticas y alguna sale rara. Con «Explicar en esta frase» aparece cerrado, como
  en DeepL. Sin él, aparece abierto, con la traducción de la frase resaltada
  en su sentido (si salió de la frase; si no, nada resaltado): quien no
  conoce la palabra ve todos los sentidos y encuentra el que da sentido a la
  frase. Desde la 1.5.10, si lo abres o lo cierras queda así en las palabras
  siguientes, también al volver a abrir el lector.

«Explicar en esta frase» abre Hy-MT2 7B solo al pulsarlo (con la misma regla
de memoria que la traducción del nivel alto) y le pregunta la traducción de
la palabra en esa frase y una explicación corta. Su traducción pasa arriba y,
con ella, cambia todo lo que depende de ella a la vez: la categoría, la
definición y el sentido resaltado en «Más significados»; la ventana dice
«Respuesta de Hy-MT2 7B» y «El diccionario proponía: …» con la que había.
Acertó 32 de 32 en la medida del ADR. Con el 1.8B (25 de 32) no se ofrece: se
equivocaba a menudo.

Si Hy-MT2 7B **ya está abierto** (porque se está traduciendo con él), la
ventana le hace sola, al abrirse, la pregunta corta de la traducción de esa
palabra y su respuesta va arriba sin pulsar nada. La ventana espera esa
respuesta: en pantalla (8 dic) la pregunta tardó entre 0.8 y 1.7 s. Esa
pregunta nunca abre el 7B ni le quita la tarjeta a la voz: sin él abierto, la
ventana es la de antes.

El 7B puede contradecirse: en «He looked after dinner for his keys.» traduce
la frase con «buscó» y a la pregunta por *looked* responde «cuidó». Por eso, si
su respuesta no aparece en la frase traducida, se le hace una pregunta más: qué
palabras de esa traducción corresponden a la palabra. Esas van arriba, en «En
esta frase», con «También respondió: …» y la frase para compararlas. Si
tampoco aparecen, el título es «Según Hy-MT2 7B» y se muestra la frase.

Medido el 8 dic con 95 búsquedas:

- en 72 la primera respuesta ya estaba en la frase, y acertó las 72;
- en las otras 23 (donde estaban sus 3 errores), con las palabras de la frase
  quedan 21 bien, 2 a medias («tuvo» por *came up with*) y ninguna mal;
- a cambio, van como en la frase («pospusimos», no «posponer»), y en 6 de esas
  23 la definición ya no se puede enlazar con un sentido y se titula «Primera
  definición del diccionario»;
- la pregunta extra tardó 1.0 a 1.3 s (3 pruebas): en 1 de cada 4 búsquedas la
  ventana espera eso de más.

#### Frases hechas

Una palabra como `give` en «She decided to give up smoking» se busca también
dentro de su verbo con partícula (*phrasal verb*): se mira alrededor de la
palabra tocada, ya sea el verbo o la partícula (`give`/`up`), con el verbo
llevado a su forma base (`gave` → `give`). La frase puede ir **junta**
(«give up», «look forward to», «put up with») o **separada** por hasta 3
palabras («turn the light off», «pick him up»). Solo cuenta si el diccionario
instalado tiene esa frase (WikDict o WordNet).

Qué va arriba lo decide la traducción de la frase: con una partícula de las
que forman verbos (`up`, `off`, `out`…) gana la frase salvo que la palabra
suelta salga en la traducción y la frase no; con solo una preposición
(«turn to me», «stand by the window») hace falta que la traducción de la
frase hecha salga en la frase. La otra opción queda a un clic, con su
traducción («Palabra suelta: look → mirar», «Frase hecha: look after →
cuidar»); al pulsarla, la ventana se vuelve a dibujar entera.

Medida el 6 dic con los datos instalados y 94 casos (47 frases hechas, 15
frases con las mismas palabras que no lo son y 32 de sentido de una palabra
suelta; Bergamot de traductor de la frase, sin el 7B abierto):

| | Antes (1.5.9) | 1.5.10 |
|---|---|---|
| Frases hechas reconocidas arriba | 0 de 47 | 42 de 47 (89 %) |
| Con una traducción aceptable arriba | 3 de 47 (casualidad) | 35 de 47 (74 %) |
| Las 15 de «trampa» (casi todas no son frase hecha), acertadas | 14 de 15 | 10 de 15 (las 5 que fallan, con la palabra a un clic) |
| Sentido de una palabra suelta | 32 de 32 | 32 de 32, igual |
| Tiempo por búsqueda (Windows PowerShell 5.1) | 68 a 98 ms | 106 a 171 ms |

Es el precio de reconocer las frases hechas: 5 falsos positivos («She turned
off the main road», «She looked up and smiled»…), todos con la palabra suelta
a un clic. Las 5 frases hechas que no salen arriba también están a un clic en
la otra opción. Las
traducciones que fallan son casi siempre las de Bergamot (`turned down`
→ «Recurrió la oferta», `set up` → «Estaban una nueva empresa») o un sentido
que WikDict no trae (`fill in` sin «rellenar»); con el 7B abierto, la pregunta
directa lo arregla.

Desde la 1.6.0, una palabra que no está en el par pedido se busca pasando por
el inglés (WikDict trae pocas palabras de portugués o italiano a español, y
muchas más hacia el inglés): cada acepción dice por qué palabra inglesa pasó
(«EN: house»), y la frase traducida sigue eligiendo cuál va arriba.

El diccionario se abre en segundo plano al arrancar (1.6 s). El proceso
residente de prueba ocupó 301 MB, frente a 239 MB del de la 1.4.1 (una
comparación aproximada, no una medida aislada). La primera búsqueda tarda 0.6 a 0.8 s
(abre Bergamot, si la frase no está ya traducida en el panel) y las siguientes,
0.1 a 0.2 s. Se apaga en Ajustes,
Diccionario y Anki, «Diccionario en el panel» (`DictionaryPanel`); el archivo para
Anki se cambia con `DictionaryAnkiFile`.

**Instalarlo:** `setup.ps1` instala también, por defecto, el diccionario del panel
([ADR 0017](adr/0017-diccionario-en-el-panel.md)): Open English WordNet 2025
(CC BY 4.0), las definiciones en español del Wikcionario (CC BY-SA 4.0, por
kaikki.org) y WikDict en-es y es-en (CC BY-SA 4.0). Son 22 MB de descarga y
unos 80 MB instalados, con el índice inverso es-en, que se baja ya armado
(0.9 MB) del mismo release que la copia de WikDict. Si esa descarga falla,
setup lo arma en el equipo: unos 20 segundos, y 6.5 minutos en uno lento.
En el instalador es la tarea «Diccionario», marcada.

Si instalaste el diccionario antes de la 1.8.0, faltan las definiciones en
español (7 MB): se completan en Ajustes, Modelos y equipo, «Descargas y
reparación».

```powershell
.\setup.ps1 -SkipDictionary     # sin diccionario
.\setup.ps1 -OnlyDictionary     # solo el diccionario
```

La lista, con el sha256 de cada archivo, está en
[config/idiomas.psd1](../config/idiomas.psd1), por idioma y por par. WikDict
rearma sus archivos cada mes, así que se baja una copia sin cambios guardada
en un release de este repositorio. Todo queda en `read_aloud_piper\diccionario`
(`oewn2025`, `wikcionario-es`, `wikdict-en-es`, `wikdict-es-en` e `inverso\es-en.tsv`).

translateLocally guarda cuántos hilos usar en
`HKCU\Software\translateLocally` (Yomika-Voice le pone 4, para no frenar la voz)
y deja una carpeta vacía en `%APPDATA%\translateLocally`. Al desinstalar no se
tocan, porque también los usa translateLocally si lo tienes aparte. De la carpeta
`traduccion` se borra lo que bajó `setup.ps1`; un modelo que hayas puesto a mano
se queda.

## Otros modelos, a mano (para desarrolladores)

Yomika-Voice reconoce también **TranslateGemma 4B** (Google), que en la prueba a
ciegas quedó entre los dos Hy-MT2 (4,05 y 4,40). No se baja solo: el
repositorio oficial pide una cuenta y aceptar las
[condiciones de Gemma](https://ai.google.dev/gemma/terms), y las copias sin
cuenta son de terceros.

1. Baja el GGUF Q4_K_M, por ejemplo `translategemma-4b-it.Q4_K_M.gguf` de
   [mradermacher/translategemma-4b-it-GGUF](https://huggingface.co/mradermacher/translategemma-4b-it-GGUF)
   (2,5 GB), y lee sus condiciones.
2. Comprueba el sha256 del archivo que bajaste:

   ```powershell
   (Get-FileHash .\translategemma-4b-it.Q4_K_M.gguf -Algorithm SHA256).Hash
   ```

   El de esa copia, cuando se probó (noviembre de 2026), era
   `81200d03e843d2ec1ece6eeafe7d13cb6e5211e1fcd336ade55790b683a08330`.
3. Ponlo en `read_aloud_piper\traduccion\modelos`, con un nombre que empiece
   por `translategemma-4b` y termine en `.gguf`. Hace falta llama.cpp del nivel
   alto (`.\setup.ps1 -OnlyTranslation -TranslationHigh`).
4. Elígelo en Ajustes, Modelos y equipo, **Modelo del traductor**, o deja que Automática
   lo use cuando quepa.

Un GGUF con otro nombre no se usa: Yomika-Voice no sabría su plantilla ni su
calidad. Para añadir otra familia hace falta su plantilla en
`Get-TranslationRequest` y su entrada en el catálogo de
`lib/ReadAloud.Translate.ps1`.

## Ajustes

| Ajuste | De fábrica | Qué hace |
|---|---|---|
| `Translate` | `$true` | Traducción activada |
| `TranslateQuality` | `'auto'` | `'auto'`, `'basic'` (Bergamot) o `'high'` (un modelo de lenguaje) |
| `TranslateReview` | `'A2'` | Si la traducción es dudosa: `'A2'` la lee con un aviso, `'A1'` lee el original, `'B'` pregunta |
| `TranslateReviewSound` | `$false` | Un sonido con ese aviso |
| `TranslateGlossary` | `@()` | Nombres y correcciones, como `@('Yomika-Voice', 'pull request = solicitud de cambios')` |
| `TranslatePriority` | `'auto'` | `'auto'`, `'voice'` o `'translation'`, cuando la voz propia y el mejor traductor no caben juntos |
| `TranslateAutoReturn` | `$true` | Volver sola a la voz propia |
| `TranslateReturnMinutes` | `15` | Minutos sin traducir antes de volver |
| `TranslateSubtitles` | `$false` | Modo subtítulos (`TranslatePractice`, el nombre de la 1.4, se sigue leyendo) |
| `TranslateModel` | `''` | El modelo del traductor, en Modelos y equipo (`'hymt2-1.8b'`, `'hymt2-7b'`, `'translategemma-4b'`) |
| `TranslateDevice` | `'auto'` | Dónde corre el modelo: `'auto'`, `'gpu'` o `'cpu'` |
| `TranslateIdleMinutes` | `10` | Minutos sin traducir tras los que se cierra el traductor (salvo el que tiene la tarjeta de la voz propia) |
| `HotkeyTranslate` | `'Ctrl+Alt+T'` | El atajo |

Las traducciones se guardan `AudioCacheMinutes` (10) en la memoria del proceso
residente, para no traducir dos veces lo mismo; no se escriben en el disco. Ver
[configuracion.md](configuracion.md#audio-guardado).

## Si algo falla

- **"No hay ningún traductor instalado"** en los ajustes: pulsa el botón que
  lleva a **Descargas y reparación**, o usa `.\setup.ps1 -Component basic`.
- **"no es el archivo esperado (sha256 …)"** al instalar la básica:
  translateLocally solo publica una versión de prueba con la etiqueta
  `latest`, y si su autor la cambia, el sha256 ya no coincide. La lectura sigue
  funcionando; abre una incidencia para que se actualice el sha256.
- **Traduce con la básica aunque pediste la alta:** el modelo no cupo en la
  memoria en ese momento. `daemon.log` dice cuánto necesitaba y cuánto había.
- **Lee el original en vez de la traducción:** ver
  [Cuando una traducción es dudosa](#cuando-una-traducción-es-dudosa).
  `daemon.log` cuenta cuántas partes fueron dudosas y por qué, sin su texto.
