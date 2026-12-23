# Pruebas

Pruebas con [Pester 5](https://pester.dev) de la parte del lector que no necesita
Piper, la tarjeta gráfica ni el proceso residente. Fijan lo que hace el código
hoy: si una falla después de un cambio, o el cambio rompió algo, o cambió la
lectura a propósito y hay que actualizar la prueba.

| Archivo | Qué prueba |
|---|---|
| `ReadAloud.Text.Tests.ps1` | `lib\ReadAloud.Text.ps1`: idioma, frases, diccionario, unidades, normalización, bloques y plan. |
| `ReadAloud.Cifras.Tests.ps1` | Millares con espacio, rangos y monedas que Piper y Kokoro leían mal, y lo que no se debe tocar. |
| `ReadAloud.Core.Tests.ps1` | `lib\ReadAloud.Core.ps1`: rutas, capas de ajustes (también las voces por idioma y los nombres de la 1.5), elección del motor y lectura y alargado de WAV. |
| `ReadAloud.Segmentacion.Tests.ps1` | Cómo se parte el texto: líneas de árbol, frases largas con un tope que crece y lo que la voz no debe leer. |
| `ReadAloud.Player.Tests.ps1` | `lib\ReadAloud.Player.ps1`: duraciones, saltos, orden de generación y pasos de velocidad y volumen, sin ventana ni audio. |
| `ReadAloud.Cache.Tests.ps1` | `lib\ReadAloud.Cache.ps1`: la clave y la caducidad del audio y de las traducciones guardadas. |
| `ReadAloud.Events.Tests.ps1` | `lib\ReadAloud.Events.ps1`: nombre y limpieza del registro de eventos, rasgos de una frase, formato de cada línea, medidas del servidor de Qwen y estado de la energía. |
| `ReadAloud.Hotkeys.Tests.ps1` | `lib\ReadAloud.Hotkeys.ps1`: leer `Ctrl+Alt+V`, validar una lista y los valores de fábrica, sin registrar nada en Windows. |
| `ReadAloud.Strings.Tests.ps1` | `lib\ReadAloud.Strings.ps1`: el idioma de la interfaz, los nombres para lectores de pantalla y que todo texto de las ventanas tenga su traducción. |
| `ReadAloud.Theme.Tests.ps1` | `lib\ReadAloud.Theme.ps1`: temas, paleta y colores en el XAML. |
| `ReadAloud.Update.Tests.ps1` | `lib\ReadAloud.Update.ps1`: versión, actualizaciones y diagnóstico, sin red. |
| `ReadAloud.Deteccion.Tests.ps1` | La detección de idioma con varios idiomas activos (ADR 0018): los perfiles de `config\idiomas`, que solo cuente lo que no es de otro idioma activo, el alfabeto, el idioma forzado por código y las abreviaturas. Las frases con tildes van escritas como `<00E9>`: el archivo es ASCII. |
| `Deteccion.Frances.Tests.ps1` | El francés frente al español y el inglés: frases que antes se leían con la voz equivocada. |
| `ReadAloud.NormalizacionIdiomas.Tests.ps1` | La normalización por idioma (ADR 0018): unidades, flechas, barra y ML con las palabras de cada `.json`, el `terms_<código>.tsv` de cada idioma, el motor por idioma en el plan y los textos de medida de la voz. |
| `ReadAloud.TraduccionIdiomas.Tests.ps1` | La traducción de los idiomas nuevos (ADR 0018): a qué idioma se traduce según el principal y el segundo, la ruta de Bergamot por el inglés, los modelos del catálogo y cómo se escriben para translateLocally. |
| `ReadAloud.Translate.Tests.ps1` | `lib\ReadAloud.Translate.ps1`, sin procesos: dirección, troceo, peticiones a los motores, elección del traductor, regla de memoria y vuelta a la voz propia. |
| `ReadAloud.Translators.Tests.ps1` | `lib\ReadAloud.Translators.ps1`, sin abrir los traductores: los mensajes de translateLocally, sus hilos, el puerto libre y la foto del equipo. |
| `Traduccion.Cola.Tests.ps1` | `lib\ReadAloud.TranslationQueue.ps1`: orden, plazos, reintentos, caché y qué se hace con una traducción dudosa. |
| `Traduccion.Verificacion.Tests.ps1` | Qué traducción se acepta: 295 frases traducidas por el motor básico (`fixtures\traduccion\correctas.tsv`), las mismas con una cifra alterada, negaciones, omisiones y los términos del usuario. |
| `Traduccion.Productor.Tests.ps1` | El hilo que traduce, con un traductor simulado: reintento, términos, caché y cambio de motor a mitad. |
| `Traduccion.Panel.Tests.ps1`, `Traduccion.Interfaz.Tests.ps1` | Las partes en el panel, los avisos y las opciones de Ajustes, sin abrir el residente. |
| `Traduccion.Descargas.Tests.ps1` | `config\traduccion.psd1`: cada pieza, por https, con su tamaño y su sha256, y en su carpeta. |
| `ReadAloud.Dictionary.Tests.ps1` | `lib\ReadAloud.Dictionary.ps1` (ADR 0017), con un WordNet y dos StarDict chicos hechos en la prueba: la palabra bajo el cursor, sus formas, la búsqueda y la traducción en esa frase. |
| `ReadAloud.DictionaryFrases.Tests.ps1` | Las frases hechas del diccionario (`give up`, `turn the light off`) y cuándo va arriba la frase o la palabra suelta. |
| `ReadAloud.DiccionarioFrances.Tests.ps1` | El diccionario con el francés: elisiones, conjugaciones, el par que se elige y las piezas de cada idioma. |
| `Desinstalar.Tests.ps1` | Qué se borra y qué se queda al desinstalar: `quitar_descargas.ps1` con archivos de mentira, carpetas enlazadas y archivos en uso, y las promesas de `instalador\read_aloud.iss` leídas como texto. No corre ningún instalador. |
| `Diccionario.Descargas.Tests.ps1` | Lo que `setup.ps1` baja para el diccionario, cómo se instala cada pieza desde su zip y el índice inverso. |
| `ReadAloud.Languages.Tests.ps1` | `lib\ReadAloud.Languages.ps1` (ADR 0018): el catálogo de idiomas con sus `.json`, los idiomas activos, el idioma principal, el segundo y a cuál se traduce; las voces de Piper del catálogo (versión fija, tamaño, sumas y licencia de cada una) y qué instala, agrega o quita `setup.ps1` con `-Languages`, `-AddLanguage` y `-RemoveLanguage`. |
| `ReadAloud.Voces.Tests.ps1` | Las voces de Piper: cuáles ofrece Ajustes, cuáles instala `setup.ps1` y cómo las comprueba, la voz más rápida para un equipo lento, lo medido de cada voz, y `setup.ps1 -RemoveLanguage` de verdad, en una carpeta aparte. |
| `ReadAloud.VoiceModels.Tests.ps1` | `lib\ReadAloud.VoiceModels.ps1`: las carpetas de voces de Qwen3-TTS, con qué motor y voz se lee cada idioma, los nombres de las voces y las que trae la persona. |
| `RutasPiper.Tests.ps1` | La ruta que recibe `piper.exe` cuando la carpeta del usuario tiene tildes o eñes, y el motivo que muestra la instalación si la prueba de la voz falla. |
| `ReadAloud.Setup.Tests.ps1` | `lib\ReadAloud.Setup.ps1`: el archivo de avance, la descarga que cuenta lo bajado y la página del asistente que lo lee. |
| `Instalador.Idiomas.Tests.ps1` | Los idiomas en el asistente y en Ajustes: las casillas, lo que baja agregar uno y las voces de un idioma sin voz alta. |
| `test_carga.py` | Que cargar la voz propia no retenga RAM (`lib\servidor_qwen.py`): con poca libre devuelve lo ya leído, con de sobra no toca nada. Sin modelo ni tarjeta. |
| `test_qwen_bloques.py` | `lib\qwen_bloques.py` (ADR 0021), con audio hecho en la prueba: qué frases van juntas, dónde se corta un bloque, cuándo no se acepta el corte y qué ancla se elige. Corre con `python -m unittest discover -s tests` y pide `numpy`. |
| `SpeechPlan.Tests.ps1` | El plan completo de cada texto de `fixtures\textos` contra `fixtures\planes`, y una prueba de humo de `read_aloud.ps1 -ShowPlan`. |
| `Ajustes.Tests.ps1` | El panel de ajustes, leído como XML sin abrir ventanas: sus páginas, las guías, Reiniciar y la marca del texto pequeño |
| `Perfiles.Tests.ps1` | Los perfiles del equipo: qué decide cada uno y qué se elegiría con distinta RAM y tarjeta (cifras simuladas), una sola voz por lectura y la muestra corta |
| `CopiaAislada.Tests.ps1` | `tools/copia_aislada.ps1`, la copia desechable para probar el lector de verdad: a medio hacer, o si alguien repone un archivo original, no arranca (código 64) ni toca los atajos, la tubería o el mutex de siempre |
| `PruebaAcotada.Tests.ps1` | Las pruebas pesadas van con presupuesto (`tools\prueba_acotada.ps1`): memoria, procesos, disco, tarjeta y tiempo. Ninguna graba la salida del equipo ni otros programas |
| `Tarjeta.Tests.ps1` | Que la memoria se mire en la tarjeta que usa la voz, y cuándo cuenta la marca de los pasos pesados |
| `EsperaVoz.Tests.ps1` | El hilo de voz entero con motores en memoria: una lectura que ya sonó con la voz propia la espera, sigue en orden y solo pasa a la básica si se pide. |
| `CesionVoz.Tests.ps1` | La cesión de la tarjeta entre la voz propia y el traductor: cuándo se cierra la voz, si el aviso de «lista» es de ese arranque y qué pasa al cancelar |
| `Componentes.Tests.ps1` | Cada pieza que se baja aparte (voces, traductores, diccionario): su estado, lo que se va al quitarla, las sumas de lo extraído y las opciones guardadas |
| `VentanaAjustes.Tests.ps1` | La ventana de Ajustes cargada de verdad, sin abrirla (`VentanaAjustes.ps1`): las opciones de la 1.6.1 guardan y aplican lo mismo, las páginas, el buscador, la página de un idioma y la de descargas. Y el teclado, el foco, los avisos y los recortes de texto en un escritorio de Windows aparte (`docs/auditoria/H5/teclado-aislado.ps1`) |
| `Barra.Tests.ps1` | La barra del reproductor angosta: el reparto de los controles y la ventana de verdad, dibujada sin mostrarla. |
| `Actualizar.Tests.ps1` | «Actualizar solo»: cómo se actualiza cada copia (con el instalador o con git, en repositorios de verdad), cuándo se aplica y el ajuste en el panel. |
| `CheckTerms.Tests.ps1` | Que `tools/check_terms.ps1 -Historial` mire solo lo que falta por subir, encuentre un término en un commit o en su mensaje, use la lista de la copia principal desde una carpeta de trabajo y avise si no hay lista. |
| `Apertura.Tests.ps1` | El acceso directo de Ajustes manda la orden a la tubería de su propia copia, sin esperar a PowerShell, y después pide la confirmación. |
| `ImportarVoz.Tests.ps1` | Que una voz agregada desde un archivo llegue al catálogo entera y probada, sin dejar restos, y que el estado de las actualizaciones se recupere de su respaldo. |
| `Codificacion.Tests.ps1` | Que cada archivo de PowerShell tenga BOM o sea ASCII: Windows PowerShell 5.1 lee como ANSI los que no tienen BOM, y una tilde escrita tal cual llega cambiada al código. |
| `MemoriaBergamot.Tests.ps1` | Reinicio del traductor entre solicitudes al superar su presupuesto de memoria. |
| `AudioContinuo.Tests.ps1` | Motor de audio continuo y su respaldo con archivos, sin dispositivo de audio: ejecuta las comprobaciones de `docs/auditoria/S3`. |
| `LecturaLarga.Tests.ps1` | Un texto largo empieza a sonar con el principio preparado: el plan por tramos da lo mismo que entero, saltar, detener o cambiar de lectura a mitad, qué audio se genera primero, cuánto por delante según la modalidad y el panel |
| `ColaAudio.Tests.ps1` | Arranque con audio guardado, salto, orden y descarte de resultados de otra lectura en el pulso de WPF. |
| `Salir.Tests.ps1` | Que el proceso residente termine al salir: el servidor atiende varias órdenes y sale con su señal interna tanto sin cliente como con una línea incompleta. La prueba usa una tubería LOCAL de nombre aleatorio, compatible con Windows aislado. `Stop-BackgroundRunspace` no se queda esperando a un hilo bloqueado; y el cierre suelta el mutex, lo anota y solo corta el proceso si queda un hilo vivo. |
| `Parar.Tests.ps1` | `parar_read_aloud.ps1` cierra los `piper.exe` de una carpeta de instalación y solo esos, con un `piper.exe` de mentira. |
| `ResumenEventos.Tests.ps1` | `tools\resumen_eventos.ps1` sobre un registro de ejemplo. |
| `Deslizadores.Tests.ps1` | Que cada deslizador del reproductor y del panel de ajustes lleve el valor al punto del clic, que su paso grande no pase de un cuarto del recorrido y que los del panel se puedan arrastrar desde la pista. También que un clic en la barra de desplazamiento, fuera del pulgar, avance una página. |

`Plan.ps1` no es una prueba: son los ayudantes que escriben un plan de lectura
como texto, para guardarlo y compararlo línea por línea.

## Correrlas

Corren en Windows PowerShell 5.1, que es donde corre el lector, y también en
PowerShell 7. Pester 5 se instala una vez, en el usuario y sin permisos de
administrador (Windows trae Pester 3.4, que no sirve). PowerShell 7 guarda sus
módulos aparte, así que ahí se instala otra vez con el mismo comando:

```powershell
Install-Module Pester -Scope CurrentUser -Force -SkipPublisherCheck
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_pester.ps1
pwsh -NoProfile -File tools\run_pester.ps1
```

Con `-Resultados archivo.xml` guarda además los resultados en formato JUnit, como
en el CI.

## Planes de referencia

`fixtures\planes\<nombre>.txt` es el plan que da hoy `fixtures\textos\<nombre>.txt`:
por fragmento, el idioma, el bloque, el tipo, la pausa, lo que dice la voz y lo
que se muestra. Usan el diccionario de `config\terms_es.tsv`.

Cuando un cambio debe cambiar la lectura (una regla nueva del diccionario, por
ejemplo), se regeneran y se revisa el diff antes del commit:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\actualizar_planes.ps1
git diff tests\fixtures\planes
```

Para probar un caso nuevo basta con agregar un `.txt` a `fixtures\textos` y
regenerar.
