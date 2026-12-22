# 0023. Generación anticipada: cuánto audio se prepara por delante

**Estado:** propuesta. **Fecha:** 22 de diciembre de 2026.

## Problema

El lector genera el texto entero en cuanto empieza, también en pausa. Es lo que
permite saltar a cualquier parte sin esperar, y se quiere conservar. Pero con
batería, en un equipo pequeño o con un texto de horas gasta procesador, tarjeta
y disco en audio que quizá no se oiga: unos 330 MB por hora con la voz propia.

## Decisión

Un ajuste nuevo, `ReadAhead`, con cinco valores. El tope cuenta el audio que hay
**por delante de la posición actual**, en tiempo de escucha: al doble de
velocidad se prepara el doble.

| Modalidad | Por delante |
|---|---|
| Automática (`auto`) | Todo. Con batería (salvo en el perfil Máximo), o si lo que falta ocuparía más de 2 GB, unos 15 min; en un equipo limitado, unos 3 min |
| Completa (`full`) | Todo |
| Equilibrada (`balanced`) | Unos 15 min |
| Limitada (`limited`) | Unos 3 min |
| Bajo demanda (`demand`) | Unos 30 s |

- **Lo elegido a mano manda.** Ni la batería ni el perfil lo cambian. Un valor
  ausente o desconocido vale como Automática.
- **Salvo el disco.** Si preparar todo dejara menos de 1 GB libre, 15 min; con
  menos de 1 GB libre, 3 min; con menos de 512 MB, 30 s. Si se pidió Completa, el
  reproductor lo avisa. Se vuelve a mirar cada 15 s.
- **Los trabajos siguen en la cola.** El residente publica desde qué fragmento y
  hasta cuál toca (`AheadFloor`, `AheadLimit`) y el hilo de voz no pasa de ahí,
  tampoco al formar los grupos de la voz propia. No se cancela ni se vuelve a
  encolar nada.
- **Un salto pasa siempre.** Lo pedido con prioridad se genera aunque esté más
  allá del tope, y el tope se mide desde ahí. Lo que quedó atrás sin generar no se
  rellena hasta que se vuelve; lo ya generado se conserva.
- **La reserva se rellena por tandas,** cuando se ha gastado el 40 %. Frase a
  frase, la voz propia generaría de una en una y la tarjeta no descansaría.
- **La pausa no cambia nada:** se sigue hasta el tope. Detener lo cancela todo.
- **La voz no cambia por esto.** Si la propia se cierra por falta de uso con la
  lectura en pausa, al seguir se espera a que cargue en vez de cambiar a mitad.

## Alternativas

- **Encolar solo lo que toca.** Obliga a rehacer la cola en cada salto y pierde el
  orden que ya cuidan los grupos.
- **Bajar los límites en Automática para todos.** Quita justo lo que se valora.
- **Topes en megabytes.** No dicen nada a quien elige; el tiempo sí.

## Lo medido

En [ANTICIPADA.md](../auditoria/H5/ANTICIPADA.md).
