# Idiomas y pronunciación

[English](languages.md) · [Guía de uso](guia.md)

## Más idiomas (demo)

Yomika-Voice trae español e inglés. Desde la 1.6.0 se pueden agregar cuatro más,
como **demo**: ningún hablante ha revisado su calidad; solo pruebas
automáticas y jueces de IA.

| Idioma | Código | Voz básica (Piper) | Descarga |
|---|---|---|---|
| Francés | `fr` | `fr_FR-siwis-medium` | 127 MB (voz 63, traducción 52, diccionario 12) |
| Alemán | `de` | `de_DE-thorsten-high` | 189 MB (114, 51 y 24) |
| Portugués | `pt` | `pt_BR-faber-medium`, de Brasil | 119 MB (63, 51 y 4) |
| Italiano | `it` | No tiene (ver abajo) | 121 MB (64, 53 y 5) |

La traducción y el diccionario se bajan solo si ya los tienes para el español y
el inglés. Se agregan y se quitan así:

| Dónde | Cómo |
|---|---|
| Al instalar | La página **Idiomas** del instalador (solo en una instalación nueva) |
| Después | Ajustes, **Idiomas y voces**: **+ Agregar idioma** o **Quitar** |
| En la consola | `.\setup.ps1 -AddLanguage fr` y `.\setup.ps1 -RemoveLanguage fr` (o `de`, `pt`, `it`) |

Con un idioma agregado:

- **Lectura:** sus frases se detectan y suenan con su voz, y las unidades, los
  importes y las abreviaturas se dicen con palabras de ese idioma.
- **Traducción:** entre el idioma principal y el segundo (Ajustes). Entre dos
  idiomas que no son el inglés, el traductor básico pasa por el inglés, así que
  pierde algo más; Hy-MT2 traduce directo.
- **Diccionario:** traducciones de WikDict, pasando por el inglés si falta la
  palabra en ese par. Las definiciones son las de la palabra en inglés
  (WordNet). El español tiene las suyas, del Wikcionario.

> **Italiano:** se lee solo con la voz de alta calidad (hace falta una tarjeta
> NVIDIA de 8 GB). La voz básica de Piper tuvo 2,47 veces los errores de una
> persona en la prueba (el límite es 1,75), así que no se ofrece y el italiano
> no se detecta hasta que elijas la de alta calidad en Ajustes. La voz de Piper
> (`it_IT-paola-medium`) se instala igual, porque de ella sale la muestra con la
> que se prepara la de alta calidad. Sin esa tarjeta, el italiano no se lee en
> voz alta.

Lo mismo, medido con las otras voces (errores de palabras frente a los de una
persona que lee las mismas frases; menos es mejor, y 1 es igual que la
persona):

| Idioma | Voz básica | Alta calidad |
|---|---|---|
| Francés | 1,05 | 0,35 |
| Alemán | 1,17 (la ligera, 0,96) | 0,58 y 0,71 |
| Portugués | 0,85 | 0,54 y 0,69 |
| Italiano | 2,47 | 0,40 y 0,47 |

El diseño y lo medido están en el
[ADR 0018](adr/0018-paquetes-de-idiomas.md).

## Las voces de cada idioma

En Ajustes, **Idiomas y voces**, cada idioma instalado muestra sus voces en
tres grupos:

| Grupo | Qué es | Qué pide |
|---|---|---|
| **Básica** | Una voz de Piper | Cualquier equipo |
| **Alta calidad** | Qwen3-TTS sin entrenar: con un timbre parecido al de la voz de Piper del idioma o, si está bajado CustomVoice, con sus voces Serena y Ryan | Tarjeta NVIDIA de 8 GB y Qwen3-TTS instalado ([voz-personalizada.md](voz-personalizada.md)) |
| **Tus voces** | Las que entrenas en «Crea tu propia voz» | Lo mismo |

La voz de alta calidad se prepara una vez por idioma, con el botón **Preparar
la voz de alta calidad** o con `.\setup.ps1 -AddQwenVoice fr`: no descarga nada
y usa la tarjeta unos minutos.

Qwen3-TTS CustomVoice es opcional y la app no lo baja: es el modelo de las
voces ya hechas (4,5 GB, Apache-2.0). Si está en la caché de modelos de la
voz, cada idioma tiene dos voces de alta calidad, Serena y Ryan. Ninguna es
hablante nativa de español ni de los idiomas demo.

Se lee con la voz marcada. **Cambiar el nombre de la voz elegida** le pone el
nombre que quieras; si lo dejas vacío, vuelve el de fábrica. Si falta la
tarjeta o la voz, ese idioma lee con Piper y los ajustes dicen por qué.

### Voces tuyas o que hayas bajado

Debajo de la lista, **Más voces, para cualquier idioma** tiene dos botones
(Ajustes no descarga nada: eliges archivos que ya tienes).

**Agregar una voz desde un archivo** acepta:

| Qué eliges | Qué necesita | Cómo se comprueba |
|---|---|---|
| El `.onnx` de una voz de Piper | Su `.onnx.json` al lado y que el idioma esté instalado | Dice una frase; si no suena, no se agrega |
| El `ajuste.json` de una voz de Qwen3-TTS | `voz.safetensors` (y `lora.safetensors` si es entrenada) en la misma carpeta; el modelo base en este equipo | Se revisa la forma de los archivos y la voz lee una frase de prueba; si no puede, no se agrega. Tarda cerca de un minuto y mientras se lee con la voz básica |

**Crear una voz desde una grabación** imita el timbre de una grabación de 10 a
30 segundos (WAV, FLAC, MP3 u OGG), sin entrenar; para que además copie tu
forma de hablar, entrénala con [voz-personalizada.md](voz-personalizada.md).
Puedes usar el modelo de Yomika-Voice (Qwen3-TTS 1.7B Base) u otro que hayas
descargado, eligiendo el `config.json` de su carpeta. Ese modelo debe ser un
Qwen3-TTS **Base** con sus pesos en `.safetensors`; solo está probado el 1.7B.
En la tarjeta cabe un modelo base a la vez: manda el de la voz del idioma
principal, y las voces hechas con otro se leen con Piper.

Qué se puede hacer con cada motor:

| | Piper | Kokoro | Qwen3-TTS |
|---|---|---|---|
| Agregar una voz descargada | Sí | No | Sí |
| Crear una desde una grabación | No | No | Sí |
| Entrenar una con la guía | No | No | Sí |
| Leer un párrafo de corrido, con el tono parejo entre frases | No | No | Sí, en español e inglés |

Con Kokoro, Yomika-Voice usa una voz para el español (Dora) y otra para el inglés
(Heart); elegir entre las demás que trae el modelo está
[propuesto](adr/0020-voz-kokoro-sin-tarjeta.md#propuesta-elegir-la-voz). Cada frase se
genera aparte, pero su tono cambia poco de una a otra (0,38 semitonos de media,
[ADR 0020](adr/0020-voz-kokoro-sin-tarjeta.md)). Voces de otros programas, como
XTTS o RVC, no funcionan.

La lectura por párrafos sirve para cualquier voz de Qwen3-TTS, también las que
agregues, crees o entrenes: la app prepara sola la referencia de cada una
([ADR 0021](adr/0021-lectura-por-bloques.md)). Solo se ha medido con una voz. En
francés, alemán, italiano y portugués todavía se lee frase por frase.

Solo se aceptan archivos de datos (`.onnx`, `.json`, `.safetensors`): los
`.pt` y `.bin` de PyTorch pueden ejecutar código al abrirse. Usa solo tu voz o
una con permiso de su dueño. Desde la consola:

```powershell
.\setup.ps1 -ImportVoice <ruta del .onnx o del ajuste.json>
```

```powershell
.\setup.ps1 -NewVoice es -Recording <audio> -VoiceTitle "Mi voz" [-BaseModel <carpeta>]
```


## Cómo decide el idioma

Cada frase recibe un puntaje por cada idioma instalado, y gana el
más alto si le saca al segundo un margen suficiente. Los puntajes se dividen
entre el número de palabras, y esa normalización es lo que permite comparar
una frase de seis palabras con un párrafo de sesenta.

Cuentan tres tipos de evidencia:

- **Palabras funcionales.** Listas de palabras que pertenecen claramente a un
  idioma. Las ambiguas se dejaron fuera a propósito: `a`, `no`, `me`, `son` y
  `van` existen en ambos y en la versión anterior inflaban el puntaje del
  español en textos que eran inglés.
- **Ortografía.** Las letras propias de cada idioma suman a ese idioma: las
  acentuadas, la eñe y los signos de apertura al español; `ç`, `è` o `œ` al
  francés; `ß` al alemán; `ã` u `õ` al portugués.
- **Terminaciones.** `ción`, `mente`, `ando` y `iendo` suman al español;
  `ing`, `tion`, `ness` y `ment` al inglés; `eau`, `eur` o `aient` al francés.

Las listas de cada idioma están en `config/idiomas/`.

Para que una frase cambie el idioma que se venía leyendo necesita al menos
cinco palabras y un idioma claro. Una frase corta o ambigua hereda el idioma
de la anterior. Así se evita que un `OK, perfecto` en medio de un párrafo
provoque un salto de voz.

Puedes ver la decisión completa sin escuchar nada:

```powershell
.\read_aloud.ps1 -ShowPlan
```

Sale el texto ya partido, con el idioma de cada parte y los puntajes del
texto completo. Es la forma de averiguar por qué algo sonó como sonó.

Si un texto concreto se resiste, fuerza el idioma:

```powershell
.\read_aloud.ps1 -Language English
.\read_aloud.ps1 -Language Spanish
.\read_aloud.ps1 -Language fr          # el código de un idioma agregado
```

Con el idioma forzado no hay segmentación: todo se lee con una sola voz.

## El diccionario de pronunciación

`config/terms_es.tsv` reescribe términos en inglés con ortografía española
antes de pasarlos a la voz española. Es un archivo de texto con un término
por línea, separado por un tabulador:

```
deploy	diplói
pull request	pul rikuést
cache	caché
API	a pe i
```

### Tu propio diccionario, desde los ajustes

No hace falta editar ese archivo: en los ajustes (el icono de la bandeja o la
tuerca del reproductor), la sección **Pronunciación** muestra todo el
diccionario, con buscador. Se elige el **idioma del texto** (español o inglés)
y la **voz que se afina** (Piper o la voz propia); al elegir una palabra se ve
cómo se dice con esa voz y se puede cambiar, probar y guardar. **Guardar** la
aplica a la lectura siguiente, sin reiniciar. **Quitar el mío** vuelve a la
versión de fábrica (o borra la palabra, si era solo tuya).

Lo tuyo se guarda en `read_aloud_piper/runtime/terminos_usuario_es.tsv` y
`terminos_usuario_en.tsv`, que las actualizaciones no tocan, y manda sobre el
diccionario de fábrica de cada idioma: `config/terms_es.tsv` y
`config/terms_en.tsv`. El de inglés sirve para siglas y nombres que la voz
inglesa lee mal (`kubectl`, `nginx`...); se aplica solo a los fragmentos que se
leen con la voz inglesa.

### Una grafía distinta para la voz propia

La voz propia (Qwen) no pronuncia igual que Piper. Una tercera columna,
opcional, es la grafía para ella; sin tercera columna, las dos voces usan la
segunda:

```
GitHub	Guit jab	Guit jap
```

Reglas del archivo:

- Separa con **un tabulador**, no con espacios.
- No distingue mayúsculas de minúsculas.
- Las líneas que empiezan con `#` son comentarios.
- Guárdalo en UTF-8, porque los acentos marcan dónde cae el énfasis.
- Los términos de varias palabras ganan sobre los de una sola, así que
  `pull request` se aplica antes que `pull`.

### Cómo añadir un término

Prueba primero cómo suena tal cual:

```powershell
.\read_aloud.ps1 -InputText "vamos a revisar el rollout"
```

Si no te convence, añade la línea al archivo, reinicia el proceso residente y
vuelve a probar. Se cierra así y la próxima lectura lo arranca con el
diccionario nuevo:

```powershell
. .\lib\ReadAloud.Core.ps1
Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
```

Para escribir la pronunciación, piensa cómo la dirías tú hablando español y
escríbela con letras españolas. Estas equivalencias cubren casi todo:

| Sonido inglés | Escríbelo así | Ejemplo |
|---|---|---|
| `sh` | `ch` | `push` → `puch` |
| `j`, `g` suave | `y` | `job` → `yob` |
| `w` | `u` | `workflow` → `uérkflou` |
| `th` | `t` | `throughput` → `trúput` |
| `h` aspirada | `j` | `hardware` → `járduer` |
| `s` inicial + consonante | `es` | `string` → `estrín` |

Pon la tilde donde cae el acento en inglés. Sin tilde, el español acentúa por
sus propias reglas y `deploy` suena `DÍploi` en lugar de `diplói`.

### Si un término sobra

Bórralo. El archivo no necesita estar completo, y una regla de más molesta
más que una de menos. Por ejemplo, si prefieres oír `data` tal cual, no
agregues la línea.

## Cuándo el diccionario y cuándo la voz inglesa

El diccionario es para palabras sueltas dentro de una frase en español. La
voz inglesa entra cuando hay frases enteras en inglés.

Esta división es intencional. Cambiar de voz a mitad de frase produce un
corte audible que molesta más que un acento aproximado, mientras que leer un
párrafo entero en inglés con voz española es justo el problema que se quería
resolver.

## Cambiar de voz

Mira las que tienes instaladas:

```powershell
.\read_aloud.ps1 -ListVoices
```

`setup.ps1` conoce estas (la lista, con sus sumas y licencias, está en
`config/idiomas.psd1`) y las descarga solas si las pones en los ajustes:

| Voz | Idioma |
|---|---|
| `es_MX-claude-high` | español de México, calidad alta |
| `es_MX-ald-medium` | español de México, más ligera |
| `es_ES-davefx-medium` | español de España |
| `en_US-lessac-high` | inglés de Estados Unidos, calidad alta (la que se instala) |
| `en_US-lessac-medium` | la misma voz, más ligera |
| `en_US-amy-medium` | inglés de Estados Unidos |
| `en_GB-alba-medium` | inglés británico |
| `fr_FR-siwis-medium` | francés de Francia (demo; `setup.ps1 -AddLanguage fr`) |
| `de_DE-thorsten-high` | alemán, calidad alta (demo; `setup.ps1 -AddLanguage de`) |
| `de_DE-thorsten-medium` | la misma voz, más ligera |
| `pt_BR-faber-medium` | portugués de Brasil (demo; `setup.ps1 -AddLanguage pt`) |
| `it_IT-paola-medium` | italiano: se instala solo para preparar la voz de alta calidad |

Elige la voz en Ajustes, Idiomas y voces, o cambia `Voices` en `config/settings.local.psd1`
(por ejemplo `Voices = @{ en = 'en_GB-alba-medium' }`), ejecuta `setup.ps1` y
reinicia el proceso residente.

`setup.ps1` las baja de una versión fija del repositorio de voces (la del
2 nov 2026) y comprueba el sha256 de sus dos archivos. Desde el 9 nov ese
repositorio reentrenó muchas voces medias con fonemas de dos letras, y el
motor que se instala (Piper 2023.11.14-2) no las carga. Si bajas una voz a
mano, toma la de esa versión o una anterior.

### En un equipo lento

`setup.ps1` mide cada voz al instalarla: cuánto tarda en generar su audio
frente a lo que dura. Si una voz alta tarda más que su audio, la lectura
esperaría entre frases, así que instala la más ligera de ese idioma
(`en_US-lessac-medium` para el inglés, `es_MX-ald-medium` para el español,
`de_DE-thorsten-medium` para el alemán), la mide y, si de verdad es más rápida, la deja elegida. La alta sigue instalada.
No lo hace si ya elegiste la voz en los ajustes: entonces los ajustes avisan,
en Idiomas y voces, con el botón **Usar la voz más rápida** (si falta, la baja,
unos 60 MB). Lo medido queda en `read_aloud_piper\runtime\voces_equipo.json`, y
**Medir este equipo** lo vuelve a medir. En el equipo de prueba con pocos
recursos (un i3-2375M sin AVX2), `en_US-lessac-high` tardaba de 4 a 8 veces lo
que dura su audio; en uno normal, menos de 0.2.

Hay muchas más en
[rhasspy/piper-voices](https://huggingface.co/rhasspy/piper-voices). Para usar
una que no esté en la lista, descarga el `.onnx` y su `.onnx.json` a
`read_aloud_piper\voices` y escribe su nombre en los ajustes.
