# 0020. Kokoro como voz básica, con Piper de respaldo

**Estado:** aceptada. **Fecha:** 17 de diciembre de 2026 (1.9.0).

## Problema

Qwen3-TTS pide una tarjeta NVIDIA de 8 GB. Los demás equipos leen con Piper, que
va en cualquiera, pero suena más mecánico. Muchos equipos sin tarjeta tienen
procesador de sobra para una voz mejor.

## Medidas

En una escucha a ciegas de nueve fragmentos contra Piper y Supertonic 3,
Kokoro-82M ganó los nueve. Factor es el tiempo de generar entre la duración del
audio, en un procesador potente de portátil; «modesto» son dos núcleos de bajo
consumo de ese mismo procesador.

| | Piper | Kokoro |
|---|---|---|
| Factor, 4 núcleos | 0,05 | 0,25 |
| Factor, modesto | 0,10 | 0,86 |
| Memoria | 0,2 GB | 0,6 a 0,8 GB |
| Descarga | 63 MB por voz | 354 MB, dos idiomas |
| Salto de tono entre frases | 0,95 semitonos | 0,38 semitonos |
| Errores de palabras | | 0 de 380 |

Cuesta de 5 a 9 veces lo que Piper. No se probó en un equipo viejo de verdad:
por eso decide la medida de cada equipo y no su categoría.

## Decisión

| Equipo | Lee | Si falla o falta |
|---|---|---|
| Básico | Piper | |
| Kokoro con factor de 0,5 o menos | Kokoro en español e inglés, Piper los demás idiomas | Piper |
| Con Qwen3-TTS | Qwen3-TTS | Kokoro si va con holgura, y después Piper |

- **Piper se instala siempre.** Arranca en el acto, ocupa poco, cubre idiomas que
  Kokoro no tiene y trae las bibliotecas que Kokoro usa.
- **El instalador** ofrece Kokoro con AVX2 y 8 GB de RAM. Después de medir Piper,
  si su factor pasa de 0,1 no la baja: no llegaría a 0,5. Si la baja y la medida
  no alcanza, la quita. Los equipos ya instalados la agregan en «Descargas y
  reparación»; la actualización no la baja por su cuenta.
- **`BasicVoice`** deja elegir a mano: automática, Kokoro o Piper.
- **El tope de 0,5** deja margen para leer a 1,5x y para cuando otro programa
  ocupa el procesador.

## Cómo

`lib/ReadAloud.Kokoro.cs` llama a `onnxruntime.dll` (1.14) y a `espeak-ng.dll`,
que ya vienen con Piper, y `lib/servidor_kokoro.ps1` lo compila al abrir con
`Add-Type` y habla el protocolo `--json-input` de Piper. Así no hay Python ni
otro ejecutable que publicar. Da los mismos fonemas que la implementación de
referencia usada en las pruebas. El modelo se baja de una versión fija de
Hugging Face, archivo por archivo y con su suma.

## Lo que se descartó

- **El programa de sherpa-onnx.** La versión 2.0.4 ya no trae espeak-ng, se salta
  palabras en español y su consola recibe mal las tildes.
- **Un servicio en Python.** Serían cientos de megas más para usar la misma
  biblioteca.
- **Kokoro para los demás idiomas.** Tiene francés, italiano y portugués, pero
  nadie los ha escuchado aquí. Alemán no tiene.

## Límites

- No imita voces: la voz propia sigue en Qwen3-TTS.
- «Escuchar» del diccionario sigue con Piper, que dice una palabra suelta antes.
- La velocidad, la variación y el ruido de Piper (`LengthScale`, `NoiseScale`,
  `NoiseW`) no la cambian.

## Propuesta: elegir la voz

`voices.bin`, que ya se baja, trae las 54 voces del modelo, y Read Aloud usa dos:
Dora y Heart. Un selector en Ajustes no pediría ninguna descarga.

| Idioma | Candidatas | Nota de sus autores |
|---|---|---|
| Español | Dora (la de hoy), Alex y Santa | Sin nota; avisan que fuera del inglés puede ser más floja |
| Inglés | Heart (la de hoy) | A |
| Inglés | Bella | A− |
| Inglés | Nicole, Emma (británica) | B− |
| Inglés | Michael, Fenrir y Puck | C+ |

Pasos: escucharlas a ciegas contra las de hoy, sobre todo Alex, que sería la primera
voz de hombre en español con Kokoro; guardar la elegida por idioma y pasarla a
`lib/servidor_kokoro.ps1` (hoy el número está fijo en `$voces`), con `en-gb` para las
británicas; y sumarla a la clave del audio guardado.

Crear una voz de Kokoro desde una grabación queda fuera: sus autores no publicaron
el codificador que haría falta
([ficha del modelo](https://huggingface.co/hexgrad/Kokoro-82M)).
