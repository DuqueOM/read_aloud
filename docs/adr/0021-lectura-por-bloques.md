# 0021. Leer por bloques, con una misma ancla

**Estado:** aceptada. **Fecha:** 17 de diciembre de 2026 (1.10.0).

## Problema

Qwen3-TTS lee cada frase sin saber qué dijo la anterior. El tono se sortea de
nuevo en cada una y a veces salta varios semitonos en mitad de un párrafo. El
[ADR 0019](0019-preparar-y-entrenar-una-voz-local.md) ya había medido que lo que
da continuidad es el contexto: ni bajar la temperatura ni poner una referencia
fija en cada frase lo arreglan.

## Medidas

Cuatro textos (tres en español y uno en inglés), dos lecturas de cada uno. Salto
es la diferencia de tono entre el final de una frase y el principio de la
siguiente; deriva, lo que baja la voz del primer párrafo al último.

| | Saltos de más de 3 semitonos | Salto máximo | Deriva en el texto largo |
|---|---|---|---|
| Frase por frase (hasta la 1.9.0) | 33,3 % | | |
| Bloque, sin ancla | 14,5 % | | |
| Bloque que sigue al anterior, con ancla | 5,7 % | | −3,2 |
| **Bloque con la misma ancla** | **9,9 %** | 5,0 | −1,7 |

En la escucha a ciegas, el encadenado ganó tres fragmentos y la misma ancla dos,
uno de ellos el texto largo completo. A ninguno de los dos se le oyeron saltos;
a la lectura frase por frase, en tres de los cinco.

Ya integrado en el lector, con los bloques de abajo, y contra la lectura frase por
frase en la misma sesión (320 frases):

| | Frase por frase | Por bloques |
|---|---|---|
| Saltos de más de 3 semitonos | 38,2 % | 12,5 % |
| Salto máximo | 9,9 | 6,3 |
| Tiempo de generar entre duración, con la tarjeta libre | 0,28 | 0,35 a 0,5 |
| Primer audio, mediana | 3,4 s | 3,7 s |

En tres lecturas con la app completa no hubo ninguna espera a mitad de la lectura,
ni a 1x ni a 1,5x, salvo después de saltar.

## Decisión

- **Las frases seguidas de un párrafo se generan como un solo texto**, hasta 180
  letras o cuatro frases, y hasta tres bloques a la vez. El grupo tarda lo que su
  bloque más largo, y casi lo mismo con uno que con tres.
- **Todos parten de la misma ancla**: una frase corta que leyó la propia voz. Así
  cada párrafo empieza en el mismo tono, y los bloques no dependen unos de otros.
  Encadenar quita algunos saltos más, pero la voz va bajando y hay que generar de
  a uno: no alcanza para leer en vivo.
- **Los primeros grupos son cortos** (dos bloques de 110 letras, tres de 90, tres
  de 130), para empezar a sonar casi tan pronto como antes y no quedarse sin audio.
  Con un segundo grupo más largo, una lectura que empieza con una frase corta
  esperaba hasta 5 s a 1,5x; así, 0,6 s como mucho en ocho lecturas, y nada a 1x. Tras un salto
  se vuelve a empezar así.
- **El audio se corta en sus pausas** y sale un WAV por frase. Resaltado, saltos,
  audio guardado y pausas siguen como estaban. El corte se elige entre los
  silencios, por dónde debería caer cada frase según sus letras y por lo largo
  del silencio. Cerca de uno de cada veinticinco cae una o dos palabras antes o
  después, porque la voz a veces sigue de largo en un punto. Donde el silencio dura
  menos de 0,15 s no se agrega pausa: ese corte no se oye, y solo el resaltado
  cambia de frase un poco antes o después. Un corte que también mira las comas
  mejoraba muy poco (de 4,9 % a 4,1 %).
- **`QwenBlocks = $false`** vuelve a la lectura frase por frase.

## El ancla

`lib/servidor_qwen.py` la hace una vez por voz e idioma, en unos doce segundos y
cuando no hay nada que leer: lee seis frases fijas y se queda con la de tono más
normal que no sea plana. La guarda en `read_aloud_piper/anclas`, con un nombre
que depende del contenido de la voz: si se vuelve a entrenar, se hace otra. Sale
de la voz de la persona, así que no va al repositorio (`.gitignore`).

Tiene que estar en el idioma que se lee: con un ancla en español, el inglés salía
con errores de pronunciación. Hay frases para español e inglés; los demás idiomas
siguen frase por frase.

## Cuando falla

- Sin ancla todavía: frase por frase.
- Un bloque que dura demasiado o muy poco, o que no tiene pausas para todas sus
  frases: se repite frase por frase.
- Cuatro bloques seguidos así: ese proceso sigue frase por frase.

## Límites

- Quedan saltos, sobre todo entre un bloque y el siguiente.
- Cada grupo tarda más (de 5 a 9 s, en vez de unos 3). Desde la 1.10.1, el que ya no
  hace falta se cancela: ver abajo.
- Los errores de palabras son los mismos que antes, salvo las que un corte corrido
  deja en la frase vecina.
- Si otro programa llena la memoria de la tarjeta, todo va de cinco a diez veces
  más lento, como antes.

## Cancelar lo que ya no hace falta (1.10.1)

En la 1.10.0, al saltar a una frase sin audio o al pedir otra lectura había que
esperar a que acabara el grupo en curso. Ahora el reproductor anota su turno en un
archivo y el servidor, que lo mira en cada paso del modelo, lo suelta. Lo que faltaba
vuelve a la cola si la lectura sigue siendo la misma.

| Espera, con la app completa | 1.10.0 | 1.10.1 |
|---|---|---|
| Tras nueve saltos seguidos, media de 5 y 6 casos | 8,0 s | 4,7 s |
| Tras nueve saltos seguidos, la peor | 11,6 s | 5,7 s |
| Al pedir otra lectura con una en marcha, media de 5 y 6 casos | 6,1 s | 5,1 s |

Lo que queda es lo que tarda el primer grupo.

Se usa un archivo y no la entrada del servidor porque esa la escribe el hilo de voz,
que está esperando la respuesta. El turno no se repite, ni al reiniciar, así que un
archivo viejo no cancela nada.

## Propuesta: los demás idiomas

Francés, alemán, italiano y portugués siguen frase por frase. No falta descargar
nada: falta prepararlos y escucharlos. Para cada uno:

1. Escribir seis frases de ancla en `FRASES_ANCLA` (`lib/qwen_bloques.py`), corrientes
   y de 10 a 18 palabras, revisadas por alguien que hable el idioma.
2. Agregar su código a la condición de `$porBloques` en `read_aloud_daemon.ps1`.
3. Medir como aquí: saltos de tono, errores de lectura y cortes, contra la lectura
   frase por frase y con un texto largo.
4. Escucharlo a ciegas con alguien que hable el idioma. Las voces de muestra no son
   nativas, y un acento raro puede notarse más en un párrafo de corrido.

Conviene empezar por el que alguien use de verdad. Un cambio de idioma a mitad de
párrafo ya empieza otro bloque.
