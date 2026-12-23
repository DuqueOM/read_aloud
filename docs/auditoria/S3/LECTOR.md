# Audio continuo en el lector completo

21 de diciembre de 2026. Copia portátil de 1.11.0-rc.5 con ventana WPF, voz Piper y dispositivo real de Windows. La señal es la que Windows recibe del proceso, sin micrófono. No es una escucha humana.

| Caso | Resultado |
|---|---|
| Lectura seguida, 6 frases, 1x | Todas completas (parecido 0,995 a 1,000), 5 uniones a 0,0 ms |
| Igual con 1.11.0-rc.4 (WPF y `PcmPreload`) | Todas completas; dos uniones montan 64 y 69 ms del silencio final |
| Lectura seguida a 0,9x | 31,877 s frente a 31,888 s esperados; WPF, 32,018 frente a 32,005 |
| Pausa de 62 s a 1x | Silencio de 61,99 s; sigue 9,5 ms antes de donde calló |
| Pausa de 62 s a 0,9x | Termina la lectura; mismo punto en el reloj (3,13 y 3,16 s); 0 reaperturas |
| Pausa de 62 s en una traducción | Silencio de 62,02 s; sigue 1,5 ms después; frases siguientes unidas a 0,0 ms |
| 6 saltos de frase y de tiempo, 4 cambios de velocidad, 10 pausas y 10 reanudaciones seguidas | Terminan; sin errores ni reaperturas |
| 46 inicios de lectura | 45 completos. Uno perdió 70 ms con voz al empezar |

El inicio incompleto fue la primera lectura de una sesión, durante una traducción y con tres lectores a la vez. No se repitió en seis intentos iguales. No se sabe si lo perdió el dispositivo o la captura.

## Con la voz propia y los traductores en la tarjeta

Tarjeta de 8 GB sin otro lector abierto. Los traductores y la voz propia no caben juntos: la voz cede la tarjeta y se lee con Piper hasta que vuelve.

| Caso | Resultado |
|---|---|
| Lectura con Qwen, 6 frases, tres veces | Todas completas, uniones a 0,0 ms. Arranque de 6,8 s, o de 12 a 18 s si antes hay que preparar el ancla del idioma (una vez por voz) |
| Traducir con Hy-MT2 7B y leer | Completa. La voz cede en 1,7 s, el traductor abre en 5,4 s y el audio llega en 9,1 a 9,6 s |
| Traducir con Hy-MT2 1.8B y leer | Completa. Traductor abierto en 2,0 s y audio en 5,4 s |
| Devolver la tarjeta y leer otro texto | La voz propia vuelve en unos 30 s y lee 6 frases completas, sin esperas en medio |
| Pausa de 62 s a mitad de frase, con Qwen | Sigue 9,3 ms antes de donde calló; las frases siguientes, unidas a 0,0 ms |
| Pausa de 62 s pedida antes del primer sonido, a 0,9x | Termina la lectura completa, 0 reaperturas |

En estos casos no hubo esperas a mitad de lectura, salvo al rehacer a propósito una frase con otra voz (0,9 s).

## Cifras con la voz propia

Leídas en el lector y transcritas con un reconocedor local. No es una escucha.

| Defecto | Causa | Después |
|---|---|---|
| «5–8 km» y «$20–$30» sin la «a» en español (tres tomas de tres), y con «minus» en inglés | Qwen recibía «5 - 8 kilómetros» | «entre cinco y ocho kilómetros», «twenty dollars to thirty dollars» |
| «10 000 metros» cifra a cifra si Qwen aún cargaba | Piper leía el texto preparado para Qwen | «diez mil metros» |

## Ventana

`ventana-uia.ps1` maneja la ventana real por UI Automation, sin mover el ratón. Tres pasadas sin fallos: ancho mínimo, ancho normal y tamaño al 160 %. Cubre el menú «…» (15 pulsaciones seguidas), Ajustes (8 vueltas, X y cambio a otra ventana), cambio de ancho en vivo, 20 pulsaciones de reproducir, saltos, ocho lecturas encadenadas, cierre automático y X durante la lectura.

Con Qwen, que tarda más en empezar, el aviso «Preparando el audio» sale al segundo y se va con el primer sonido. La X durante esa espera oculta la ventana y no vuelve sola.

No cubre: arrastrar los bordes con el ratón, varios monitores ni otra escala de Windows.

Red: 26 procesos vigilados durante las tres pausas, ninguna conexión externa.

Cambio de altavoces a audífonos durante una lectura de 50,5 s, hecho por una persona: siguió bien. El registro da la lectura completa, 0 esperas y 0 reaperturas: Windows movió la salida sin cortarla. La vuelta al reproductor de archivos, para cuando el dispositivo falla del todo, solo está probada con un fallo simulado. El 22 de diciembre se provocó ese fallo a los 2,5 s dentro de una copia y se capturó la salida real: el reproductor de archivos siguió la frase, los 206 trozos con voz aparecen y se repiten 331 ms (`lector-cobertura.py`). La desconexión real de un dispositivo no se probó.

## Fallo a mitad de frase, con dispositivo simulado

22 de diciembre. `fallo-simulado.ps1` no suena ni abre la salida del equipo: un dispositivo simulado recibe una rampa, así que cada muestra dice su sitio. 45 casos, en Windows PowerShell 5.1 y en PowerShell 7: al principio, en la mitad y al final de la frase, a 0,75x, 0,9x, 1x, 1,25x, 1,5x y 2x, tras una pausa, tras un salto y con el dispositivo parado.

| Medida | Resultado |
|---|---|
| Entregado y sin sonar cuando falla | De 140 a 200 ms, los cinco tramos de 40 ms. Se descarta y vuelve a sonar |
| Punto en que sigue, a 1x | No falta nada; repite hasta 29 ms |
| Punto en que sigue, a otra velocidad | Repite hasta 46 ms y se adelanta hasta 51 ms. A más de 1x cada tramo de 40 ms ya se salta parte de la frase |
| Lectura sin fallo | Entregada entera, de la primera muestra a la última |

El motor sabe dónde se cortó. Los 331 ms repetidos de la captura real no salen de ahí: lo que queda es la búsqueda del punto dentro del archivo, que hace el reproductor de Windows. Por eso ahora recibe un archivo con solo lo que falta de la frase y lo abre desde el principio, como cualquier otra. **Falta repetir la captura real con este cambio.** También sigue el silencio mientras abre ese archivo y, si el dispositivo no vuelve, hasta 4 s de intentos antes de cambiar.

De los 70 ms del principio: lo entregado empieza en la primera muestra, así que el motor no los pierde. Si faltan, es después de entregarlos (Windows o el dispositivo) o en la captura. No se añadió un silencio de entrada, porque retrasaría todas las lecturas por algo sin demostrar.

Escucha de una persona, el mismo día: aprobadas las uniones entre frases, «que conviene» y las cifras en español e inglés, con la voz propia y con Piper.

Herramientas: `lector-fisico.ps1` (lanza la copia y le manda órdenes; suena), `Captura` (señal), `lector-analiza.py` (frases y uniones) y `lector-corte.py` (punto de la pausa). `lector-fisico.ps1` exige una copia con su propia tubería.
