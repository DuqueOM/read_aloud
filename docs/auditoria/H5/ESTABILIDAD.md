# Perfiles, falta de memoria y generación anticipada, con el lector completo

22 de diciembre de 2026, rama de desarrollo. Copias aisladas (`tools/copia_aislada.ps1`) con ventana, voz, traductores, tarjeta de 8 GB y salida de audio reales. Textos sintéticos. La voz de la tarjeta se creó para la prueba con audio sintético. Una pasada por caso, salvo donde se dice.

## Traducción con cada perfil

Segundos hasta el primer avance del audio, y MiB. Cada perfil arranca de nuevo; «frío» es su primera traducción.

| Perfil | Traductor y voz | Frío | Caliente | Todo traducido (frío) | Tarjeta, pico | RAM del lector |
|---|---|---|---|---|---|---|
| Limitado | Bergamot en el procesador, Piper | 2,9 | 1,2 y 0,8 | 1,6 | 1011 (sin usarla) | 1419 |
| Equilibrado | Bergamot en el procesador, voz de la tarjeta | 6,4 | 3,3 y 6,0 | 1,3 | 5581 | 11 143 |
| Automático | Hy-MT2 7B en la tarjeta, Piper | 11,1 | 1,2 y 1,2 | 12,1 | 6112 | 6925 |
| Máximo, antes | Hy-MT2 1.8B en el procesador, voz de la tarjeta | 10,8 | 5,3 y 7,1 | 7,0 | 5608 | 11 242 |
| Máximo, corregido | Hy-MT2 7B en la tarjeta, Piper | 11,6 | 1,4 y 1,2 | 12,8 | 6194 | 6909 |

Máximo elegía un traductor peor que Automático si había RAM libre. Ahora elige primero el traductor.

En un mismo proceso se pasó por Automático, Limitado, Equilibrado, Máximo (No y luego Sí) y Automático. Cada uno usó la ruta que anunciaba Ajustes. Limitado soltó la tarjeta en 5,4 s. El No dejó Equilibrado. Cancelar paró la traducción en la parte que hacía y la voz volvió en 25 a 27 s.

## Otro programa llena la tarjeta (5,5 GB)

| | Antes | Después |
|---|---|---|
| Primer audio | 6,3 s | 1,5 s |
| RAM del lector | 8383 MiB | 391 MiB |
| RAM libre del equipo | 983 MiB | 1464 MiB |
| Voz de la tarjeta | Cargaba igual, con la tarjeta a 400 MiB del límite | Espera; empieza a cargar 25 s después de haber sitio |

Con la tarjeta llena, Máximo tradujo con Bergamot y leyó con Piper. Ninguna lectura se perdió.

## Pausa, fallo y Detener

| Caso | Resultado |
|---|---|
| Pausa de 62 s | Silencio de 62,04 s; sigue a 3,6 ms de donde calló; 0 reaperturas |
| Fallo de la salida durante la pausa (provocado) | 4,1 s de silencio, no se reanuda sola; al seguir termina con el respaldo |
| Detener a los 0,4, 1,5 y 3 s, y en pausa (Piper) | Nada nuevo pasado 1 s y sin WAV sueltos. A los 0,4 s acabó la frase que ya se generaba (0,16 s) y se descartó |
| Igual a los 1,5 y 5 s, y en pausa (voz de la tarjeta) | Igual; la lectura siguiente funciona |

Pendiente: desconectar un dispositivo de verdad.

## El principio que falta

A veces la captura no trae los primeros milisegundos de la primera lectura. El resto cuadra a 0,0 ms. El audio está entero en el WAV y el lector lo entrega.

| Lector completo, primera lectura tras abrirlo | Lecturas | Con pérdida |
|---|---|---|
| Una captura | 22 | 3 (100, 380 y 710 ms con voz) |
| Dos capturas independientes a la vez, dos lectores arrancando juntos | 23 | 9 (10 a 390 ms) |

En 4 de esas 9, las dos capturas del mismo lector no perdieron lo mismo: por ejemplo 60 ms una y nada la otra. Ahí **lo perdió la medida, al menos en parte**. En las otras 5 perdieron lo mismo (10 a 110 ms), justo donde Windows dejó de entregar datos a las dos. Para esas no se sabe si se oyó.

Con señales sintéticas y procesos sencillos:

| Caso | Inicios | Con pérdida |
|---|---|---|
| Procesos que se solapan, y otros dos pausando sin parar | 108 | 0 |
| Tres procesos a la vez, procesador ocupado | 60 | 3 (20 a 30 ms), siempre el primer inicio |
| Tres procesos a la vez, sin carga | 30 | 0 |
| Un proceso, con y sin carga | 28 | 0 |

Aparte, una tanda agotó la memoria del equipo por un error del propio guion, ya corregido: solo sonaron 21 inicios de 30 y 2 perdieron 20 ms. No cuenta.

Ocurre sobre todo al abrir el audio por primera vez con el equipo ocupado. No hay un fallo demostrado del lector y no se ha cambiado nada. Para cerrarlo hace falta una grabación por cable o una escucha, con el equipo en silencio. Grabar la salida del dispositivo no sirve: recoge también lo que suene de otros programas.

Por lo mismo, los inicios incompletos que aparecen en `S3/LECTOR.md` no prueban que faltara sonido.

## Retraso al soltar la tarjeta

Abrir la salida (`waveOutOpen`) tardó 383 ms en vez de 10 a 40, y en cinco pasadas el audio avanzó entre 0,3 y más de 1,5 s después de estar lista la frase. No se pierde nada.

## Generación anticipada

Hoy se encola el documento entero al empezar. La pausa no la detiene.

| | Piper | Voz de la tarjeta |
|---|---|---|
| Preparado durante la pausa | 367 s de audio en 21 s (17 veces lo que dura) | 69 s en 24 s (2,9 veces) |
| Procesador mientras tanto | 60 % del total | 4 % |
| Tarjeta mientras tanto | No la usa | 51 a 61 % |
| Salto en pausa a algo listo, al seguir | 0,1 a 0,3 s | 0,17 s |
| Salto en pausa a algo pendiente: listo en | 1,1 s | 7,7 s |
| Salto sonando a algo listo | 0,17 a 0,35 s | 0,12 s |
| Salto sonando a algo pendiente | 1,2 a 1,4 s | 7,6 s |
| Tras Detener | 0 fragmentos, procesador al 2 % | 0 fragmentos, tarjeta al 3 % |

Un documento de 41 fragmentos quedó entero en pausa y el procesador volvió a cero. La RAM del lector no crece con lo preparado: 304 a 307 MiB. Crece el disco, unos 300 MiB por hora de audio. El salto en pausa sigue en pausa.

El coste de cada segundo de audio es el mismo se genere cuando se genere. Solo se desperdicia lo que no se llega a oír.

Aparte: el arranque crece con el documento, porque el plan y el panel se arman en el hilo de la ventana antes de sonar. Corregido después: con 200 000 caracteres empieza a sonar en 0,9 s ([ARRANQUE.md](ARRANQUE.md)).

| Caracteres | Primer audio |
|---|---|
| 5340 | 1,7 s |
| 32 215 | 5,7 s |
| 202 420 | 22,6 s (10,9 el plan; ya había 38 fragmentos listos) |

## Cómo repetirlo

`H5/perfiles-fisico.ps1`, `H5/anticipada-fisico.ps1`, `S3/detener-fisico.ps1`, `S3/lector-fisico.ps1` (`-Case pausa -Hold 62`), `S3/respaldo-fisico.ps1` y `S3/inicio-senal.py`. Los tres primeros se niegan a usar una copia sin aislar.
