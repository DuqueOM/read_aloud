# Consolidación: disco, memoria, motores bloqueados y uso seguido

22 de diciembre de 2026. Copias aisladas, volumen 0 y textos sintéticos, siempre
dentro de `tools/prueba_acotada.ps1`, que corta con menos de 1000 MB de RAM
libre. Un equipo de 16 GB con una tarjeta de 8 GB: los tiempos no son promedios
de otros equipos.

## Disco

- El audio es de 16 bits y un canal: 44 100 bytes por segundo con Piper (22 050 Hz) y 48 000 con Kokoro y la voz propia (24 000 Hz). Son 151 y 165 MiB por hora.
- Los 300 MiB por hora vistos antes eran el audio más su copia guardada, que solo se recortaba con la voz en reposo. Ahora se recorta también trabajando.
- Antes de cada grupo se comprueba el sitio real. Con menos de 512 MB libres solo se genera lo que toca oír; con menos de 256 MB no se escribe nada.

| Espacio simulado, lector real | Fragmentos nuevos | |
|---|---|---|
| 400 MB | 0 por adelantado en 8 s | Lo que toca oír sí se genera |
| 100 MB | 0, también al saltar | Un solo aviso en pantalla y en el registro |
| Vuelve el sitio | Sigue a los 1,6 s | Sin tocar nada |

## Memoria de la voz propia

| | Antes | Ahora |
|---|---|---|
| Memoria comprometida al importar las bibliotecas | 2795 MB | 1296 MB |
| RAM libre mínima al cargar, sin lector | 683 a 860 MB | 1061 a 1190 MB |
| RAM que retiene leyendo | 1,4 GB y subiendo | unos 150 MB |

- **Qué era.** OpenBLAS reservaba memoria por cada hilo, en dos bibliotecas. Y los pesos leídos y los grafos grabados seguían contando como RAM en uso.
- **Qué queda.** El proceso compromete 7,4 GB leyendo, porque Windows cuenta la memoria de la tarjeta (4,5 GB). No hay una segunda copia del modelo, salvo la que se guarda en RAM al leer una voz sin LoRA después de una con LoRA.
- **La bajada más honda** dura 4 s y viene de grabar los grafos, no de los pesos: unos 850 MB que Windows pasa al archivo de paginación. Grabar menos tamaños la reduciría, a cambio de generar más despacio. No se cambió.
- **Al cerrar** se devuelve todo en 1,7 s.
- **Los instrumentos** gastan de 100 a 280 MB. El lector, unos 290; cada Piper abierto, 170.

## Motores bloqueados

Se suspende el proceso de Piper de verdad (`fallos-fisico.ps1`):

| Caso | Resultado |
|---|---|
| Detener | Responde en 1 ms |
| Otra lectura | Con voz a los 4,0 s; antes, 9,0 |
| Nadie toca nada | La misma lectura sigue sola a los 127 s |
| Cerrar | 0,3 s, sin procesos vivos |

Los 120 s de Piper y los 300 s de la voz propia cuentan solo segundos sin
avance. Un motor lento que gasta procesador o avisa de un paso no se reinicia,
con un máximo de 10 minutos.

## Generación anticipada

Cambiar de modalidad seis veces con la lectura sonando, con Piper
(`modo-fisico.ps1`): sin cortes, mismos procesos de voz, 0 audios borrados y 0
fragmentos generados dos veces. Con la voz propia, lo mismo: siempre `qwen`, un
solo proceso y ninguna espera a mitad.

Con la voz propia y el lector completo, una pasada por modalidad, voz de prueba
sintética y volumen 0 (`anticipada-fisico.ps1 -Card -NoWarmup`):

| | Bajo demanda | Equilibrada | Completa | Automática |
|---|---|---|---|---|
| Primera frase, voz ya cargada | 4,9 s | 4,9 s | 4,7 s | 5,3 s |
| Audio listo tras la pausa (14 s en la primera, 25 en las demás) | 31 s, y se detiene | 75 s | 76 s | 54 s |
| Procesador en pausa | 50 % de un núcleo, 2 % con la reserva llena | 100 % | 100 % | 98 % |
| Salto a algo listo, sonando | 108 ms | 172 ms | 136 ms | 137 ms |
| Salto a algo pendiente, sonando | 7,3 s | 7,9 s | 7,8 s | 9,2 s |
| Al seguir tras la pausa | 191 ms | 125 ms | 174 ms | 131 ms |
| Tarjeta en uso, máximo del equipo | 6258 MiB | 6284 MiB | 6185 MiB | 6219 MiB |
| Audio en disco al final de la pausa | 2,8 MB | 6,9 MB | 7,0 MB | 5,0 MB |
| Tras Detener | 0 fragmentos | 0 | 0 | 0 |

La voz genera a unas 2,8 veces lo que dura el audio. En Automática fue más
despacio con el mismo ajuste que Completa: el equipo estaba en uso y tenía 1,1 GB
libres. Un salto a algo pendiente cuesta lo que tarda un grupo, de 7 a 9 s: por
eso conviene preparar por delante.

## Uso seguido

40 vueltas con el mismo lector (`resistencia-fisico.ps1`), 311 s. Cada una hace
lecturas nuevas y repetidas, saltos, pausa, velocidad, reemplazos, Ajustes, un
cambio de perfil y una traducción.

| | Vuelta 1 | Vuelta 20 | Vuelta 40 |
|---|---|---|---|
| Memoria privada del lector | 362 MB | 404 MB | 391 MB |
| Memoria de .NET | 107,1 MB | 117,3 MB | 120,4 MB |
| Identificadores | 1096 | 1071 | 1068 |
| Hilos | 54 | 48 | 48 |
| Audios sueltos | 0 | 0 | 0 |

La memoria de .NET sube 0,2 MB por vuelta y cada vez más despacio. No hay fuga
de procesos, hilos, identificadores ni archivos.

## Arranque

Cinco repeticiones por largo. Mediana y, entre paréntesis, mínimo y máximo.

| Caracteres | Suena (ms) | Texto entero preparado (s) | Mayor bloqueo de la ventana (ms) | Detener (ms) |
|---|---|---|---|---|
| 5 000 | 568 (506 a 636) | 0,6 | 63 | 171 |
| 30 000 | 615 (587 a 625) | 4,0 | 69 | 220 |
| 200 000 | 964 (834 a 989) | 32 | 138 | 248 |
| 500 000 | 1546 (1468 a 1713) | más de 45 | 177 | 362 |

El plan por partes da lo mismo que el de la rc.11 de una vez: 43 documentos con
cifras, tablas, listas y párrafos, 10 018 fragmentos idénticos.

## Lectores de pantalla

Los avisos cambiaban en pantalla y no se anunciaban, por dos causas: nadie
avisaba del cambio, y `powershell.exe` arranca WPF con una accesibilidad antigua
que no conoce ese aviso. `anuncios-fisico.ps1` escucha desde otro proceso, como
haría Narrador: 0 avisos antes, 1 ahora. No sustituye la prueba de una persona.

Las nueve páginas de Ajustes y sus subpáginas, en español e inglés, a 800 x 600 y
a 600 x 400: 391 a 407 textos por pasada y ninguno recortado ni fuera.

## Sin medir

- La modalidad Limitada con la voz propia por separado: se cortó dos veces al cargar, por RAM. Solo se probó al cambiar a ella con la lectura sonando.
- El cierre por falta de uso y la vuelta de la voz propia, en esta rama (`reposo-fisico.ps1`): la prueba está escrita y espera a que haya unos 2,5 GB libres.
- Las pausas de horas y el disco realmente lleno. El segundo, a propósito.
