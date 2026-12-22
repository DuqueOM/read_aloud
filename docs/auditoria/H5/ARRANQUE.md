# Arranque de textos largos

Medido el 22 de diciembre de 2026 en un equipo con Windows 11, con Piper en español y una copia aislada, dentro del presupuesto de `tools/prueba_acotada.ps1`. Una pasada por fila, con textos sintéticos distintos y sin audio guardado. Milisegundos desde la orden.

| Caracteres | Versión | Ventana | Primer lote a la voz | Primer audio listo | Empieza a sonar | Texto entero preparado | Detener y cerrar | Lector |
|---|---|---|---|---|---|---|---|---|
| 5089 | antes | 855 | 245 | 876 | 1013 | 439 | 184 | 303 MiB |
| | ahora | 240 | 123 | 405 | **614** | 602 | 213 | 288 MiB |
| 30 064 | antes | 3688 | 216 | 4100 | 4543 | 1785 | 303 | 362 MiB |
| | ahora | 257 | 154 | 449 | **634** | 3563 | 205 | 303 MiB |
| 200 080 | antes | 19 560 | 507 | 20 215 | 21 099 | 10 166 | 942 | 438 MiB |
| | ahora | 654 | 472 | 752 | **946** | 25 977 | 264 | 335 MiB |
| 500 049 | ahora | 1365 | 1026 | 1322 | **1549** | 80 934 | 345 | 393 MiB |

«Empieza a sonar» es el primer avance del reloj del reproductor, no una medida acústica. El pico de memoria pedida por todo el árbol de procesos fue de 892 MB antes y 672 MB ahora con 200 000 caracteres, y de 873 MB con 500 000.

El texto entero tarda más en quedar preparado porque se hace en tramos de unos 30 ms por pulso mientras suena. Aun así va muy por delante de la voz: 200 000 caracteres son unas cuatro horas de audio.

## Qué lo causaba

1. **El plan se hacía entero antes de mostrar nada.** Ahora se parte lo que da para empezar y el resto se hace en cada pulso. Lo único que exige el texto entero (idioma y bloques) cuesta 0,5 s con 200 000 caracteres.
2. **Preparar una frase creaba cinco evaluadores de PowerShell, hubiera o no cifras que cambiar,** y agotaba la caché de expresiones de .NET. De 4,45 a 1,03 ms por frase, con 28 016 salidas idénticas.
3. **El panel llevaba una pieza por palabra.** Ahora lleva una por frase y solo la que suena se parte en palabras. Con 1500 frases, construirlo bajó de 1970 a 403 ms y la memoria de 290 a 159 MiB.
4. **Cada audio que llegaba recorría la lectura entera** (109 ms con 3700 frases) y cada cambio de frase la repintaba. Ahora lo primero ocupa como mucho una décima parte del tiempo y lo segundo solo toca las frases que cambian.

## Defecto encontrado de paso

Tras saltar adelante y volver, las frases que quedaban sin generar en medio iban detrás de todo el resto del texto. Lo mismo un audio que había que rehacer. En un texto largo, la lectura podía quedarse esperando minutos. Ahora se generan en su lugar.

## Cómo repetirlo

`H5/arranque-fisico.ps1` dentro de `tools/prueba_acotada.ps1`. Las regresiones están en `tests/LecturaLarga.Tests.ps1`.
