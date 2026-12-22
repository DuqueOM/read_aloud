# Generación anticipada: comprobación

22 de diciembre de 2026. Copia aislada, voz de Piper, documento sintético de
32 215 caracteres (241 fragmentos, unos 35 min de audio), una pasada por
modalidad. Los tiempos son del reloj interno del reproductor; no se graba audio.
Guiones: `anticipada-fisico.ps1` y `continuidad-fisico.ps1`, dentro de
`tools/prueba_acotada.ps1`.

## En pausa y con saltos (pruebas reales)

| | Bajo demanda | Limitada | Equilibrada |
|---|---|---|---|
| Audio preparado en pausa, y ahí se detiene | 37,5 s | 176 s | 896 s |
| CPU con la reserva llena | 5 % de un núcleo o menos | menos del 5 % | menos del 5 % |
| Audio en disco | 3,2 MB | 14,8 MB | 75,7 MB |
| Salto a algo listo, sonando | 125 ms | 105 ms | 111 ms |
| Salto a algo pendiente, sonando | 697 ms | 621 ms | 676 ms |
| Salto a algo pendiente, en pausa (audio listo) | 618 ms | 1028 ms | 637 ms |
| Tras Detener | 0 fragmentos | 0 | 0 |

Lectura seguida en Bajo demanda a 2x durante 40 s: 17 fragmentos, ninguna espera
después del arranque.

## Sin medir

La voz propia: la prueba se cortó sola porque el equipo bajó de 1 GB de RAM
libre. Por cuentas, con lo medido antes (genera a 2,9 veces lo que dura, y un
grupo tarda hasta 7,6 s), la reserva de 30 s se rellena cuando quedan 18 s de
escucha, más de lo que tarda un grupo. Es una estimación.

La batería y el disco lleno se comprueban con valores simulados en
`tests/LecturaLarga.Tests.ps1`.
