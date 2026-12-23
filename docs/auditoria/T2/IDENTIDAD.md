# Identidad vocal: calibración

21 de diciembre de 2026. Audio local ya generado, en el procesador. Sin escucha humana ni síntesis nueva.

| Pregunta | Resultado |
|---|---|
| ¿Separa voces la frase entera? | Voz propia de 0,942 a 0,984 (430 audios, con tristeza, alegría, ironía y tensión, en tres idiomas). Voces ajenas, 0,927 como máximo (490) |
| ¿Ve un cambio al final de la frase? | La frase entera, el 28 % con 2 s de otra voz. La peor ventana de 2 s, el 100 % (60 casos por duración) |
| ¿Y uno más corto? | 57 % con 1,5 s y 8 % con 1 s |
| Umbral de esta voz, ventana de 2 s | 0,9257. Con la mitad no usada: 0,56 % de falsas alarmas (1 de 178) y 0 de 180 ajenas sin ver |
| Coste | Unos 7 ms por segundo de audio en el procesador. En la tarjeta, dentro del servidor, de 20 a 80 ms por grupo |

El único audio propio claramente bajo es un bloque de 14,7 s en inglés, con parecido bajo de principio a fin (0,907). Al escucharlo se reconoce a la misma persona, pero suena encajonado. Le falta casi todo por encima de 4 kHz: unos 19 dB menos que la mediana de las otras tomas en inglés. Es un defecto de la toma. Con el umbral 0,9257 se habría rehecho; la causa no se conoce.

Un clon de la misma voz hecho con otro motor puntúa como propio: mide el timbre, no el motor.

Con Qwen cargado se cambió a propósito una frase por otra voz, dos veces. Las dos se detectaron (0,894), se rehicieron (0,967 y 0,938) y la lectura salió completa. En las frases normales de cinco lecturas no hubo falsas alarmas. La primera medida tardaba 10,9 s; ahora se hace al cargar la voz. Rehacer una frase suma unos 4 s a su grupo. El aviso de voz dudosa, cuando tampoco sirve la segunda toma, solo se probó con dobles.

## Tomas opacas y frases cortas

22 de diciembre de 2026. En el procesador, con audio ya generado y 120 trozos propios y 120 ajenos (150 y 160 en los cortos).

| Pregunta | Resultado |
|---|---|
| ¿Perder agudos basta para parecer otra voz? | No del todo. Atenuar 19 dB por encima de 4 kHz baja el parecido 0,01 y deja el 2 % bajo el umbral; 30 dB, 0,02 y el 4 %. La toma encajonada bajó 0,05: tiene algo más que agudos de menos |
| ¿Se arregla ecualizando antes de medir? | En las simuladas sí. En la toma real no: 0,907 y 0,909. No se usa |
| ¿Se puede medir una frase de menos de 2 s? | Con esta voz y trozos de 1,5 s, 0 de 150 falsas alarmas y 0 de 160 ajenas sin ver; con 1 s, 0,7 % y 0; con 0,6 s, 5,3 %. Frases propias enteras de 1,5 a 2 s: 0 de 26 bajo el umbral |
| ¿Y dos frases cortas juntas? | Con 1 s ajeno de cada 2 solo se ve el 52 %. No se usa |

Hay un solo caso real de toma opaca, así que no hay regla automática que separe un defecto de calidad de un cambio de voz. Rehacer la frase una vez sirve para los dos. El registro anota ahora los agudos de cada toma dudosa (la típica, -23 dB; la encajonada, -44 dB) para poder clasificar los próximos casos. No cambia el número de repeticiones.

Las frases de 1,5 a 2 s se miden solo si la calibración de esa voz lo confirma. Un `identidad.json` anterior sigue igual hasta que se calibre de nuevo.

Límites: la prueba de cambio pega dos voces distintas; una deriva real puede ser más leve. No se encontró el audio de la lectura 25, así que no se ha comprobado que este umbral la habría detectado.
