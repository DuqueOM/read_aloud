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

## Qué queda y si conviene compilarlo

Con 200 112 caracteres y 1484 fragmentos, en Windows PowerShell 5.1 (sin ventana ni voz, tercera pasada en las operaciones sueltas):

| Pieza | Cuándo | Coste | ¿Se nota? |
|---|---|---|---|
| Idioma del documento | Una vez, antes de sonar | 373 ms | Es lo mayor que queda en el arranque |
| Texto legible y bloques | Una vez, antes de sonar | 267 ms | Poco |
| Partir y preparar una frase | En segundo plano | 3,0 ms | No: cada una da unos 8 s de audio |
| Volver a estimar lo que falta | Con audio nuevo, hasta una décima parte del tiempo | 46 ms | No |
| Reordenar la cola tras un salto | Una vez por salto, en el hilo de voz | 35 ms | No: el audio tarda unos 600 |
| Posiciones, tope por delante y destino de un salto | En cada pulso o salto | menos de 1 ms | No |

**No se pasa nada a C# ni a Rust.** Estimar y colocar en C# baja de 46 a 0,1 ms, pero compilarlo cuesta de 140 a 400 ms al abrir y la persona no notaría la diferencia. Lo que manda en la espera es la síntesis (Piper, Kokoro o Qwen), que ya es código nativo. Rust añadiría además un binario por arquitectura que firmar, instalar y actualizar. El audio continuo ya usa C# (`lib/ReadAloud.Audio.cs`), compilado en segundo plano: si alguna de estas piezas llegara a notarse, ese es el camino, sin dependencias nuevas.

El siguiente paso útil sería decidir el idioma con una muestra del texto. Ahorraría unos 0,3 s con 200 000 caracteres, y puede cambiar el resultado en documentos mezclados. No se hizo: el objetivo de 5 s ya se cumple con 0,9.

## Cómo repetirlo

`H5/arranque-fisico.ps1` dentro de `tools/prueba_acotada.ps1`. Las regresiones están en `tests/LecturaLarga.Tests.ps1`.
