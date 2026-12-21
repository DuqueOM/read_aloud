# Identidad vocal: calibración

21 de diciembre de 2026. Audio local ya generado, en el procesador. Sin escucha humana ni síntesis nueva.

| Pregunta | Resultado |
|---|---|
| ¿Separa voces la frase entera? | Voz propia de 0,942 a 0,984 (430 audios, con tristeza, alegría, ironía y tensión, en tres idiomas). Voces ajenas, 0,927 como máximo (490) |
| ¿Ve un cambio al final de la frase? | La frase entera, el 28 % con 2 s de otra voz. La peor ventana de 2 s, el 100 % (60 casos por duración) |
| ¿Y uno más corto? | 57 % con 1,5 s y 8 % con 1 s |
| Umbral de esta voz, ventana de 2 s | 0,9257. Con la mitad no usada: 0,56 % de falsas alarmas (1 de 178) y 0 de 180 ajenas sin ver |
| Coste | Unos 7 ms por segundo de audio en el procesador. Falta medirlo en la tarjeta, dentro del servidor |

El único audio propio claramente bajo es un bloque de 14,7 s en inglés, con parecido bajo de principio a fin. No se sabe si se oye distinto.

Un clon de la misma voz hecho con otro motor puntúa como propio: mide el timbre, no el motor.

Límites: la prueba de cambio pega dos voces distintas; una deriva real puede ser más leve. No se encontró el audio de la lectura 25, así que no se ha comprobado que este umbral la habría detectado. La repetición y el aviso se probaron con dobles, no con Qwen cargado.
