# Contrato de la tarjeta gráfica entre el lector y los pasos pesados

Para quien escriba o cambie un paso que use la tarjeta (transcribir, limpiar,
entrenar). Describe lo que el lector hace hoy; no pide cambiar nada en los
pasos que ya dejan la marca con `proceso_qwen/gpu.py` o `lib/reserva_gpu.py`.

## La marca

| | |
|---|---|
| Dónde | `gpu_ocupada`, en la carpeta de trabajo de la voz (`QwenWorkDir`) |
| Contenido | El número del proceso dueño, en ASCII, sin nada más |
| Quién la escribe | Solo el proceso que va a usar la tarjeta, antes de cargar nada |
| Quién la borra | El mismo dueño, y solo si el número sigue siendo el suyo. El lector nunca la escribe ni la borra |

El dueño es el proceso que **sigue vivo mientras se usa la tarjeta**: en un
entorno virtual de Python es el intérprete (`os.getpid()`), no el lanzador que
abre `python.exe`; en un lote, el que lanza los pasos.

## Qué hace el lector

| Situación | Resultado |
|---|---|
| Aparece la marca y la voz está sin uso | El servidor de la voz la mira cada pocos segundos, termina y suelta la memoria |
| Aparece a mitad de una lectura | La voz termina el grupo que está generando y se cierra. El resto de esa lectura va con la voz básica, sin cortar |
| Hay un traductor en la tarjeta | Se cierra entre dos partes, o en la revisión siguiente. Lo que falte se traduce en el procesador |
| Se pide otra lectura o traducción | No se carga nada en la tarjeta |
| Desaparece la marca, o muere el dueño | La voz vuelve sola cuando hay memoria libre, nunca a mitad de una lectura |

Cuándo está ocupada (`Test-GpuBusyFile`):

- **Dueño vivo:** ocupada.
- **Dueño terminado, cancelado o caído:** libre, aunque el archivo siga ahí.
- **Número reutilizado:** si el proceso que hoy tiene ese número empezó más de
  un minuto después de escribirse la marca, es otro programa: libre.
- **Vacía o sin poder leerse:** se está escribiendo, así que ocupada. Vacía
  durante más de 10 segundos: libre.
- **Otro contenido:** libre.

La consecuencia para quien la escribe: **no reescribir la marca de un proceso
que no sea el propio**, ni ponerle una fecha anterior al inicio del dueño.

## Qué debe hacer el paso pesado

1. Reservar con `reserva_gpu.reservar(marca, vivo)`. Si devuelve `False`, otro
   trabajo tiene la tarjeta: no cargar nada y decir cuál es la espera.
2. **Esperar a que la memoria quede libre** antes de cargar. La marca es un
   aviso, no una garantía inmediata: ceder tardó unos 2 s en las medidas, pero
   un grupo largo puede tardar más. Con el tiempo agotado, no cargar encima.
3. Al terminar, cancelar o fallar, `reserva_gpu.liberar()`. Si el proceso se
   corta a la fuerza, Windows suelta la reserva y la marca queda obsoleta: el
   siguiente puede reservar sin borrarla antes.

Dos trabajos a la vez: `reserva_gpu` usa además un bloqueo del sistema
(`cuda0.lock`, en `%LOCALAPPDATA%\Yomika-Voice`), así que gana uno solo, aunque
sean de carpetas distintas. `gpu.py` no lo usa: mira la marca y después la
escribe, y dos pasos que empiecen en el mismo instante pueden creer los dos que
la tienen. Un paso nuevo debe usar `reserva_gpu`.

## Límites conocidos

- La reserva y la marca valen para **una** tarjeta. Con varias, el lector usa
  siempre la misma (la que diga `CUDA_VISIBLE_DEVICES` o, sin ella, la de más
  memoria) y trata cualquier marca como suya, aunque el paso corra en otra.
- `reserva_gpu.reservar` pregunta si el número de la marca vive, pero no
  detecta el número reutilizado como hace el lector: en ese caso raro se niega
  a empezar. Pasarle un `vivo` que compare la hora de inicio lo resuelve.
- El lector ve la marca de la voz que tiene elegida, no el `cuda0.lock`.

## Cómo se comprueba

`tests/Tarjeta.Tests.ps1` (el lector) y `tests/test_reserva.py` (el paso
pesado), con procesos dormidos que hacen de dueño: vivo, cancelado, caído,
número reutilizado, marca a medio escribir y dos trabajos en carrera. Con la
voz y el traductor de verdad, `docs/auditoria/H5/turnos-fisico.ps1`, también con
un dueño simulado. **Falta probarlo con un entrenamiento real.**
