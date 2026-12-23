# 0022. Perfiles del equipo: cuánto puede usar Read Aloud

**Estado:** aceptada. **Fecha:** 22 de diciembre de 2026 (1.11.0).

## Problema

Qué voz lee, con qué traductor y dónde corre cada uno se decide con cinco
ajustes repartidos por el panel. Quien solo quiere «que no pese» o «lo mejor que
haya» tiene que conocerlos todos, y nada explica por qué se usa un motor y no
otro.

## Decisión

Un ajuste nuevo, `DeviceProfile`, con cuatro valores. Un perfil **no reescribe**
los ajustes de la persona: mientras está elegido manda sobre unos cuantos, que
se ven apagados, y al volver a Automático valen los de siempre.

| Perfil | Sobre qué manda | Tarjeta gráfica |
|---|---|---|
| Automático (`auto`) | Nada. En un equipo pequeño (hasta 4,5 GB de RAM o 2 procesadores lógicos), Piper y el traductor básico, y solo donde el ajuste también esté en automático | Como hasta ahora |
| Equipo limitado (`limited`) | Piper, traductor básico en el procesador, con dos hilos como mucho y por debajo de los demás programas | No se usa |
| Equilibrado (`balanced`) | La prioridad es la voz | Un solo modelo pesado: la voz propia o el traductor, nunca los dos |
| Máximo (`maximum`) | Voz siempre cargada, traductor de la mejor calidad donde quepa | Las dos cosas si caben; si no, por turnos |

- **Automático mira lo que el equipo tiene, no lo que le queda libre.** Con la
  memoria libre como criterio, el motor cambiaría al rozar un límite.
- **Ningún perfil se salta los márgenes** de memoria ni la marca de los pasos
  pesados ([contrato-tarjeta.md](../contrato-tarjeta.md)). Lo que no cabe no se
  carga, tampoco en Máximo.
- **Máximo elige primero el traductor.** El de más calidad que quepa sin hacer
  esperar a mitad de la lectura; la voz propia se cierra mientras tanto si no hay
  sitio para los dos. Con la nota conjunta de siempre, un rato con RAM libre
  bastaba para que Máximo usara un traductor peor que Automático (medido).
- **Máximo se confirma.** Antes de guardarlo dice cuánta memoria puede ocupar
  con lo que hay instalado, cuánta hay libre y si la voz propia tendrá que
  cerrarse mientras traduce el modelo grande. La respuesta por defecto es No.
- **Ningún perfil cierra programas de la persona.**
- **Una lectura no cambia de voz a mitad.** Si empezó con la básica porque la
  propia cargaba, sigue con ella hasta el final; la siguiente ya usa la propia.
  Solo cambia antes si la voz falla, si otro paso pide la tarjeta o si la persona
  cambia un ajuste o pide volver a su voz.
- **La nota de Ajustes** dice con qué se leería y se traduciría en ese momento y,
  si hay algo mejor que no cabe, por qué, con las cifras.

## La muestra corta

Una frase fija con la voz que leería en ese momento. No carga la voz propia: si
no está en memoria, suena la básica y lo dice. Lo que se abre para la muestra se
cierra después. Suena en un reproductor aparte, así que la lectura se pausa y
sigue en el mismo punto, con su velocidad. No guarda nada, no usa el
portapapeles y se cancela con el mismo botón.

## Lo que está medido y lo que no

La elección en equipos de 4 a 32 GB de RAM y de 0 a 24 GB de tarjeta está probada
con cifras **simuladas** (`tests/Perfiles.Tests.ps1`): dice qué se elegiría, no
cuánto tardaría. En un equipo real solo se probó uno, con una tarjeta de 8 GB.
Los umbrales de equipo pequeño son una decisión prudente, no una medida. Tampoco
se ha probado con un entrenamiento real en marcha, solo con dobles que dejan la
misma marca.
