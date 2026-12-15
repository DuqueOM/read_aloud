# Pruebas

Pruebas con [Pester 5](https://pester.dev) de la parte del lector que no necesita
Piper, la tarjeta gráfica ni el proceso residente. Fijan lo que hace el código
hoy: si una falla después de un cambio, o el cambio rompió algo, o cambió la
lectura a propósito y hay que actualizar la prueba.

| Archivo | Qué prueba |
|---|---|
| `ReadAloud.Text.Tests.ps1` | `lib\ReadAloud.Text.ps1`: idioma, frases, diccionario, unidades, normalización, bloques y plan. |
| `ReadAloud.Core.Tests.ps1` | `lib\ReadAloud.Core.ps1`: rutas, capas de ajustes (también las voces por idioma y los nombres de la 1.5), elección del motor y lectura y alargado de WAV. |
| `ReadAloud.Deteccion.Tests.ps1` | La detección de idioma con varios idiomas activos (ADR 0018): los perfiles de `config\idiomas`, que solo cuente lo que no es de otro idioma activo, el alfabeto, el idioma forzado por código y las abreviaturas. Las frases con tildes van escritas como `<00E9>`: el archivo es ASCII. |
| `ReadAloud.NormalizacionIdiomas.Tests.ps1` | La normalización por idioma (ADR 0018): unidades, flechas, barra y ML con las palabras de cada `.json`, el `terms_<código>.tsv` de cada idioma, el motor por idioma en el plan y los textos de medida de la voz. |
| `ReadAloud.TraduccionIdiomas.Tests.ps1` | La traducción de los idiomas nuevos (ADR 0018): a qué idioma se traduce según el principal y el segundo, la ruta de Bergamot por el inglés, los modelos del catálogo y cómo se escriben para translateLocally. |
| `ReadAloud.Languages.Tests.ps1` | `lib\ReadAloud.Languages.ps1` (ADR 0018): el catálogo de idiomas con sus `.json`, los idiomas activos, el idioma principal, el segundo y a cuál se traduce; las voces de Piper del catálogo (versión fija, tamaño, sumas y licencia de cada una) y qué instala, agrega o quita `setup.ps1` con `-Languages`, `-AddLanguage` y `-RemoveLanguage`. |
| `ReadAloud.Voces.Tests.ps1` | Las voces de Piper: cuáles ofrece Ajustes, cuáles instala `setup.ps1` y cómo las comprueba, la voz más rápida para un equipo lento, lo medido de cada voz, y `setup.ps1 -RemoveLanguage` de verdad, en una carpeta aparte. |
| `SpeechPlan.Tests.ps1` | El plan completo de cada texto de `fixtures\textos` contra `fixtures\planes`, y una prueba de humo de `read_aloud.ps1 -ShowPlan`. |
| `Ajustes.Tests.ps1` | El panel de ajustes, leído como XML sin abrir ventanas: qué va en las opciones avanzadas (y qué queda fuera), su valor por defecto, la guía de uso, «Crea tu propia voz» y «Reiniciar Read Aloud» (también en la bandeja), y que la guía de uso solo enlace a lo que existe. |
| `CheckTerms.Tests.ps1` | Que `tools/check_terms.ps1 -Historial` mire solo lo que falta por subir, encuentre un término en un commit o en su mensaje, use la lista de la copia principal desde una carpeta de trabajo y avise si no hay lista. |
| `Codificacion.Tests.ps1` | Que cada archivo de PowerShell tenga BOM o sea ASCII: Windows PowerShell 5.1 lee como ANSI los que no tienen BOM, y una tilde escrita tal cual llega cambiada al código. |
| `Salir.Tests.ps1` | Que el proceso residente termine al salir: el bucle de la tubería de `read_aloud_daemon.ps1`, en una tubería propia, sale al despertarlo con `Send-PipeWakeUp`; `Stop-BackgroundRunspace` no se queda esperando a un hilo bloqueado; y el cierre suelta el mutex, lo anota y solo corta el proceso si queda un hilo vivo. |
| `Deslizadores.Tests.ps1` | Que cada deslizador del reproductor y del panel de ajustes lleve el valor al punto del clic, que su paso grande no pase de un cuarto del recorrido y que los del panel se puedan arrastrar desde la pista. También que un clic en la barra de desplazamiento, fuera del pulgar, avance una página. |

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
