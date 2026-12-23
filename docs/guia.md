# Guía de uso

[English](guide.md) · Español · [Página del proyecto](../README.es.md)

Cómo se usa Yomika-Voice, paso a paso, sin nada técnico. Lo más detallado está
en [configuracion.md](configuracion.md) (todos los ajustes),
[traduccion.md](traduccion.md) (la traducción) y
[problemas.md](problemas.md) (qué hacer si algo falla).

## 1. Instalarlo

Baja `Yomika-Voice-Setup-<versión>.exe` de la
[página de versiones](https://github.com/DuqueOM/yomika-voice/releases/latest)
y ábrelo. Funciona en Windows 10 y 11 de 64 bits, sin permisos de
administrador. El asistente baja las voces (unos 200 MB), la traducción y el
diccionario si los marcas, y al terminar abre Yomika-Voice.

El instalador no está firmado y Windows SmartScreen puede mostrar un aviso. Comprueba el origen y compara la suma SHA-256 del archivo con la del `.sha256` de la misma versión. La coincidencia comprueba la integridad de la descarga, pero no certifica quién la publicó. Si desconoces el origen o las sumas difieren, detente.

Yomika-Voice queda en la bandeja del sistema, junto al reloj. Si marcaste
«Abrir al iniciar Windows», arranca solo cada vez.

## 2. Leer un texto

1. Selecciona el texto en cualquier programa: el navegador, Word, un PDF, el
   correo. No hace falta copiarlo.
2. Pulsa **Ctrl+Alt+V**.

La espera inicial depende del equipo, la longitud del texto y la voz elegida. Las frases siguientes se preparan mientras escuchas. Yomika-Voice distingue el español del inglés frase por frase y
lee cada una con la voz de su idioma, y dice los términos técnicos como los
diría una persona («GitHub», «pull request»). También puede leer francés,
alemán, portugués e italiano, si [los agregas](idiomas.md#más-idiomas-demo).

### Los atajos

| Atajo | Qué hace |
|---|---|
| `Ctrl+Alt+V` | Leer lo seleccionado |
| `Ctrl+Alt+X` | Detener |
| `Ctrl+Alt+P` | Pausar o continuar |
| `Ctrl+Alt+,` y `Ctrl+Alt+.` | Retroceder o avanzar 10 segundos |
| `Ctrl+Alt+R` y `Ctrl+Alt+L` | Más rápido o más lento |
| `Ctrl+Alt+T` | Traducir lo seleccionado y leer la traducción |

Cada atajo se cambia en **Ajustes, Atajos de teclado**: haz clic en el atajo y
pulsa la combinación nueva. En los teclados en español Ctrl+Alt es lo mismo
que AltGr; si eliges una combinación que con AltGr escribe algo (como la @),
Yomika-Voice no la activa y te dice por qué.

## 3. El reproductor

Mientras lee aparece una barra pequeña sobre las demás ventanas.

![La barra flotante mientras lee](media/player.png)

De izquierda a derecha:

| Botón | Qué hace |
|---|---|
| `-10` y `+10` | Retroceder o avanzar 10 segundos (el salto se cambia en Ajustes, Lectura) |
| Reproducir | Pausar o continuar; al terminar, vuelve a leer desde el principio |
| `1x` | La velocidad: clic para elegir, o la rueda del ratón sobre él |
| Altavoz | El volumen: clic para ajustarlo, o la rueda del ratón |
| La barra | Por dónde va la lectura; un clic o arrastrar salta a ese punto |
| Traducir | Traduce lo que se está leyendo (si hay traducción instalada) |
| Copiar | Mientras se lee una traducción, la copia |
| Subtítulos | Mientras se lee una traducción, cambia el modo subtítulos (ver la sección 5) |
| `≡` | Abre o cierra el panel con el texto |
| Tuerca | Abre los ajustes |
| Alfiler | «No cerrar al terminar», para la lectura o para la traducción |
| `X` | Detiene y cierra la barra |

La etiqueta de la izquierda dice el modo: **Lectura · auto** (o el idioma, si
solo hay voz de uno) o **Traducción · auto › ES**. La barra se mueve con la
pestaña de arriba; doble clic en ella la devuelve a la esquina.

Arrastrando sus lados se ensancha o se angosta (desde la 1.5.6): primero se
achica la barra de posición, después los controles pasan a dos filas y, en lo
más angosto, Copiar, Subtítulos, la tuerca y el alfiler quedan en un menú
`...`.

## 4. El panel de texto

El botón `≡` despliega el texto que se está leyendo.

![El panel de texto: la frase que suena resaltada y lo ya leído atenuado](media/panel.png)

- La frase que suena va resaltada, y dentro de ella la palabra que se está
  diciendo, un poco más fuerte. Lo ya leído queda atenuado. La palabra se
  calcula por lo que dura el audio: puede ir una por delante o por detrás (se
  apaga en Ajustes, Apariencia, «Resaltar la palabra que se lee»).
- **Un clic en una frase** salta a ella.
- **Arrastrar** selecciona texto; el clic derecho lo copia.
- **Ctrl+clic en una palabra** abre el diccionario (ver la sección 6).
- El panel cambia de tamaño desde cualquiera de sus lados y esquinas.

## 5. Traducir

Selecciona un texto en inglés o en español y pulsa **Ctrl+Alt+T** (o el botón
Traducir del reproductor mientras lees). Yomika-Voice traduce al otro idioma, sin
conexión, y lee la traducción. Con [más idiomas](idiomas.md#más-idiomas-demo)
(francés, alemán, portugués o italiano), traduce a tu idioma principal, y lo que
ya está en ese idioma, al segundo; los dos se eligen en Ajustes, Idiomas y voces. En el panel, cada frase traducida va en
grande con su original en pequeño justo debajo, así puedes seguirlos a la vez.
El texto pequeño de la frase que suena va con el color de acento, y así se
distingue cada idioma de un vistazo; en una frase larga, solo la parte que va
con lo que suena, aunque cambie el orden de las palabras (Ajustes, Traducción,
«Marcar en la otra versión lo que se lee»).

El **modo subtítulos** hace lo contrario: lee el original, con la voz de su
idioma, y pone la traducción debajo de cada frase. Sirve para practicar un
idioma: oyes el inglés y lees el español debajo, o al revés. Se activa en
Ajustes, Traducción, o con el botón de subtítulos del reproductor mientras se
lee una traducción: la lectura sigue en la misma frase, en el otro modo.

Hay dos niveles: **Básica**, ligera y más literal; y
**Alta**, con un modelo de lenguaje, más natural, si el equipo tiene memoria
para él. Con **Automática** (Ajustes, Traducción, «Calidad de la
traducción»), Yomika-Voice elige la mejor que cabe en cada momento. Más detalle
en [traduccion.md](traduccion.md).

Si en la traducción cambia una cifra, se pierde una negación o falta algo,
Yomika-Voice lee el original y te avisa. Para dudas menores, elige qué hacer en
**Si la traducción es dudosa**. En **Nombres y correcciones** puedes escribir un
nombre que no se debe traducir o cómo prefieres un término, como `pull request =
solicitud de cambios` ([cómo funciona](traduccion.md#nombres-y-correcciones)).

## 6. El diccionario

En el panel de texto, **Ctrl+clic en una palabra** (o clic derecho y
«Buscar»; en inglés, el menú nombra la frase hecha, por ejemplo «Buscar «give
up»») abre una ventana pequeña con:

- su pronunciación y «Escuchar»;
- la traducción que le corresponde en esa frase, y de dónde sale esa frase
  traducida (la del panel o la de Bergamot); si ninguna traducción de la palabra
  sale en la frase, lo dice: «Primer significado del diccionario»;
- si la palabra forma parte de un verbo con partícula en inglés (`give up`,
  `turn the light off`, `look forward to`), la ventana muestra la frase hecha y,
  a un clic, la palabra suelta (y al revés). También puedes seleccionar de 2 a 6
  palabras y, con el clic derecho dentro de la selección, buscar la frase
  entera;
- la definición, con su traducción debajo;
- «Más significados»: los demás sentidos, con sus definiciones y ejemplos y la
  traducción de cada uno;
- «Guardar», que la agrega a un archivo para estudiar con
  [Anki](https://apps.ankiweb.net/) (por defecto
  `Documentos\Yomika-Voice\palabras_anki.csv`; se cambia en Ajustes,
  Diccionario y Anki).

![La ventana del diccionario con la palabra «sentence»: su traducción en la frase y la definición con su traducción](media/diccionario.png)

Funciona sin conexión con palabras en inglés, en español y en los idiomas que
agregues. Las definiciones son siempre las de la palabra en inglés. Si el
diccionario no está instalado, la ventana lo dice y lleva a descargarlo.

## 7. Los ajustes

La tuerca del reproductor, doble clic en el icono de la bandeja o el acceso
«Yomika-Voice» del escritorio abren los ajustes. Todo se guarda y se aplica al
instante. La ventana se cierra sola cuando haces clic fuera de ella (en el
reproductor, en el escritorio) o pasas a otro programa; también con `Esc`, la ✕
o la tuerca. No se cierra mientras tiene abierto un cuadro suyo (el archivo de
Anki, o la pregunta al actualizar o al restablecer).

A la izquierda están las categorías y un buscador: escribe una palabra («tema»,
«pausa», «descargar») y salen las opciones que la llevan, de cualquier página.

| Categoría | Qué hay |
|---|---|
| Apariencia | Idioma de la aplicación, tema y color, tamaño y opacidad del reproductor, el panel de texto, la letra y la palabra resaltada |
| Idiomas y voces | Agregar un idioma; en la página de cada uno, su voz (básica, de alta calidad o tuya), el nombre de la voz y quitarlo; agregar una voz desde un archivo o crearla desde una grabación; el idioma principal y el segundo |
| Lectura | Las pausas, el salto de los botones, cerrar al terminar y el idioma de los textos cortos |
| Traducción | Activarla, la calidad, qué hacer si es dudosa, tus nombres y correcciones, el modo subtítulos, lo que se marca en la otra versión y cerrar al terminar |
| Diccionario y Anki | El diccionario del panel y el archivo para Anki |
| Pronunciación | Cómo se dice cada palabra: busca una, cámbiala, pruébala y guárdala |
| Atajos de teclado | Cambiar cada atajo |
| Modelos y equipo | Descargas y reparación, «Medir este equipo» y lo técnico: el rendimiento de la voz propia, la prioridad de la tarjeta gráfica, el modelo del traductor y dónde corre |
| Acerca de | La versión, las licencias, buscar actualizaciones, copiar el diagnóstico, esta guía y «Reiniciar Yomika-Voice» |

Lo técnico sale solo si tu equipo lo usa. Si no lo tocas, Yomika-Voice elige lo
mejor para él. Y si una voz tarda más que su audio, Ajustes ofrece «Usar la voz
más rápida».

Dos ajustes de Modelos y equipo deciden cuánto usa Yomika-Voice: el
[perfil del equipo](configuracion.md#perfil-del-equipo), que limita memoria y
tarjeta gráfica, y la [generación anticipada](configuracion.md#generación-anticipada),
que decide cuánto audio se prepara por delante.

**Descargas y reparación** (en Modelos y equipo) dice qué piezas tienes, cuánto
ocupan y cuánto baja lo que falta. Desde ahí descargas la traducción Alta o el
diccionario, quitas lo que no uses (va a la Papelera de reciclaje) y, con
«Comprobar», reparas lo que se haya dañado. Más detalle en
[configuracion.md](configuracion.md#descargas-y-reparación).

<p align="center">
  <img src="media/ajustes.png" width="31%" alt="Los ajustes: apariencia">
  <img src="media/ajustes_idiomas.png" width="31%" alt="Los ajustes: idiomas y voces">
  <img src="media/ajustes_traduccion.png" width="31%" alt="Los ajustes: traducción">
</p>

<p align="center">
  <img src="media/ajustes_pronunciacion.png" width="31%" alt="Los ajustes: pronunciación">
  <img src="media/ajustes_atajos.png" width="31%" alt="Los ajustes: atajos de teclado">
  <img src="media/ajustes_descargas.png" width="31%" alt="Los ajustes: descargas y reparación">
</p>

## 8. El icono de la bandeja

El icono junto al reloj dice que Yomika-Voice está activo. Su menú (clic
derecho):

- **Ajustes**.
- **Volver a la voz propia**: solo aparece si la voz propia le dejó la
  tarjeta gráfica al traductor.
- **Guía de uso**: esta página.
- **Reiniciar Yomika-Voice**: lo cierra y lo vuelve a abrir. Sirve si algo se
  traba (una voz que no suena, un atajo que no responde).
- **Salir de Yomika-Voice**: lo cierra del todo, con sus atajos.

## 9. Actualizar

Desde la 1.5.4, Yomika-Voice **se actualiza solo** (Ajustes, Acerca de,
«Actualizar solo», activado de fábrica): al abrirse, y una vez al día, busca
una versión nueva en GitHub; si la hay, la baja, comprueba su suma SHA-256 y
la instala cuando no estás leyendo. Yomika-Voice se cierra, se actualiza sin
ventanas y vuelve a abrirse solo; al volver, un globo junto al reloj dice la
versión nueva. Tus ajustes y tus cambios de pronunciación se conservan.

Si lo apagas, aparece «Avisarme cuando haya una versión nueva». Mientras
esté activo, el lector seguirá consultando GitHub. Apaga ambos para detener
las consultas automáticas. Consulta [Privacidad y conexiones](privacidad.md).
Y siempre está «Buscar actualizaciones»: si hay una versión nueva,
«Descargar e instalar» lo baja, comprueba su suma, actualiza y vuelve a abrir
Yomika-Voice en Acerca de, para que veas la versión nueva.

Si después de actualizar algo se ve como antes, usa «Reiniciar Yomika-Voice»
(en Acerca de o en el menú de la bandeja). Si sigue igual, mira
[problemas.md](problemas.md) o abre una incidencia en
[GitHub](https://github.com/DuqueOM/yomika-voice/issues) con «Copiar
diagnóstico».

Para desinstalar, abre Aplicaciones en la configuración de Windows, busca Yomika-Voice y elige Desinstalar. Tus ajustes, tu historial y tu diccionario se conservan, salvo que respondas que quieres borrarlos.

## 10. Otras voces y tu propia voz

En Ajustes, Idiomas y voces, cada idioma muestra las voces que tiene. Hay tres
formas de sumar una, de la más fácil a la más larga:

- **Agregar una voz desde un archivo:** una voz de Piper o de Qwen3-TTS que ya
  bajaste.
- **Crear una voz desde una grabación** de 10 a 30 segundos, sin entrenar. Copia
  el timbre, no la forma de hablar. Pide una tarjeta NVIDIA de 8 GB y Qwen3-TTS
  instalado.
- **Crea tu propia voz:** entrenarla con tus grabaciones, con la misma tarjeta.

Las dos primeras están explicadas en
[idiomas.md](idiomas.md#voces-tuyas-o-que-hayas-bajado). Usa solo tu voz o una
con permiso de su dueño.

Si tu voz falla o falta memoria, la lectura que la usaba la espera. Con «Seguir con
la básica» continúa desde la misma frase.

Para la tercera, Yomika-Voice puede leer con una voz entrenada por ti con Qwen3-TTS, si tienes
una tarjeta NVIDIA de 8 GB o más. Es un proceso para quien se maneja con la
consola: [voz-personalizada.md](voz-personalizada.md) explica cómo preparar
las grabaciones, entrenar la voz y dejarla leyendo aquí. En Ajustes, Idiomas y
voces, «Crea tu propia voz» abre esa guía.

Sin entrenar nada, cada idioma puede tener además una voz de **alta calidad**
(la misma tarjeta): [idiomas.md](idiomas.md#las-voces-de-cada-idioma).
