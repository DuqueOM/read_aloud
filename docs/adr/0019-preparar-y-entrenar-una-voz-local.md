# 0019. Preparar, probar y entrenar una voz local en Windows

**Estado:** propuesta, para después de cerrar lo pendiente (la 1.6.0 incluida). **Fecha:** 8 de diciembre de 2026; ampliado el 15 de diciembre de 2026 con el tono, la lectura por bloques, las personalidades y un candidato de transcripción. **Alcance:** creación de voz y su integración con el lector. La numeración continúa después del ADR 0018. La propuesta amplía los ADR 0001–0014 y se coordina con 0015, 0016 y 0018. Cada capacidad nueva se habilita después de probarla en el equipo y la ruta correspondientes.

## Problema y decisión propuesta

Hoy se puede obtener una voz a partir de videos con música y varios hablantes. La guía documenta una voz de prueba, unas 70 grabaciones y 1438 clips revisados. El coste principal para la persona es escuchar, corregir y elegir. La aplicación debería conservar ese trabajo aunque cambie el modelo, se suspenda un entrenamiento o se lleve el proyecto a otra PC.

Desde «Crea tu propia voz» se ofrecerían tres entradas: probar una muestra corta, preparar grabaciones limpias de una persona y buscar una persona en grabaciones mezcladas. Las tres comparten proyecto, referencias, textos y revisión. Una prueba se escucha antes de activar la voz. El usuario decide si quiere dedicar más material y tiempo a entrenarla.

En esta fase se proponen dos destinos de ejecución: procesador x64 en Windows y NVIDIA con CUDA comprobado. Un equipo con gráfica integrada o dedicada de otra marca puede usar la ruta CPU. La aceleración por otras arquitecturas queda para otro ADR. El entrenamiento local sin gráfica dedicada es un objetivo experimental de primera clase. Para declararlo soportado se exige completar el ciclo hasta la lectura en un equipo real sin CUDA. Clonar con una muestra sirve para probar el timbre, pero por sí solo no verifica entrenamiento.

## Modelos y tareas

La entrada y la salida determinan qué se puede conectar. Para leer una traducción se encadenan texto original → traductor → texto destino → sintetizador. Para transcribir una grabación se conserva primero lo dicho en el idioma original. Introducir su traducción como etiqueta de entrenamiento enseñaría al modelo una correspondencia incorrecta.

| Modelo o herramienta | Entrada → salida y aplicación | Decisión |
|---|---|---|
| Piper y las voces ONNX del catálogo | Texto → audio, voz fija | Lectura en CPU y respaldo mientras la GPU esté ocupada. Seleccionar voz instalada del idioma destino. |
| Qwen3-TTS 12Hz 1.7B Base | Texto y referencia → audio de la persona. Tras el ajuste, texto y perfil entrenado → audio | Referencia de calidad actual. La variante **Base** ofrece clonación. Conservar la ruta del servidor para el perfil entrenado. Transcripción y traducción corresponden a otras etapas. |
| Qwen3-TTS 12Hz 0.6B Base | Mismo objetivo de síntesis, modelo menor | Primer candidato a clonación y ajuste en CPU. Verificar tokenizador, dimensiones, capas LoRA, memoria y calidad de forma independiente. El adaptador de 1.7B depende de su modelo base. |
| OmniVoice | Texto y referencia → audio; también admite diseño por descripción | Comparador opcional de clonación. Exportar WAV, texto e idioma a JSONL, crear tokens con su propio tokenizador y usar su receta LoRA solo si la prueba inicial lo justifica. Código Apache-2.0 y pesos preentrenados CC-BY-NC según la ficha. Mantenerlo fuera del paquete predeterminado. |
| VoxCPM2 | Texto y referencia → voz sintetizada | Comparador secundario si persiste un defecto concreto de prosodia. Medir en la PC destino antes de incorporarlo al catálogo. |
| Whisper large-v3 / faster-whisper | Audio → texto; Whisper multilingüe ofrece además traducción del habla **al inglés** | Mantener la transcripción contextual actual en CUDA. Probar faster-whisper con INT8 en CPU, comparando tamaños y errores en español. La función de traducción de Whisper tiene un destino específico. Para traducir texto entre los pares del lector se usa la ruta de traducción. |
| Qwen3-ASR 1.7B | Audio → texto en el idioma hablado | Segunda lectura del clip. Incluir nombres propios del proyecto como contexto y conservar íntegro el resultado automático junto al corregido. |
| Bergamot / Hy-MT2 1.8B o 7B | Texto → texto traducido | Reutilizar los adaptadores y pares instalados, con la política de prioridad del lector. Leer con la misma voz una muestra traducida, si se prueba, combina traductor y sintetizador del idioma destino. |
| Mel-Band RoFormer, wav2vec2, WavLM Large, SQUIM | Separación de pista vocal, alineación de palabras, representación del hablante y estimación de calidad, respectivamente | Reutilizar los pasos existentes. Separar música y voz deja juntas las personas que hablan simultáneamente. Una estimación de calidad tampoco identifica al hablante. |
| pyannote Community-1 | Audio → turnos, agrupaciones de hablantes y superposiciones | Experimento para conversaciones. Funciona en CPU y admite CUDA. El acceso a los pesos requiere aceptar condiciones. Conservar la salida con solapes y la exclusiva para asociar palabras. |

Chatterbox multilingüe y Piper con conversión RVC quedan como comparaciones históricas del ADR 0001. En esa prueba RVC conservó en gran medida la entonación de Piper. Para un nuevo motor exigimos una mejora audible o una ventaja concreta de acceso, idioma, memoria o tiempo.

**Fuentes primarias para comprobar arquitectura, capacidades y licencias al fijar una revisión:** [Qwen TTS 1.7B](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-Base), [Qwen TTS 0.6B](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-Base), [Qwen ASR](https://huggingface.co/Qwen/Qwen3-ASR-1.7B), [Whisper](https://github.com/openai/whisper), [faster-whisper](https://github.com/SYSTRAN/faster-whisper), [turnos de hablantes](https://huggingface.co/pyannote/speaker-diarization-community-1), [OmniVoice](https://huggingface.co/k2-fsa/OmniVoice), [recetas de entrenamiento](https://github.com/k2-fsa/OmniVoice/tree/master/examples), [VoxCPM2](https://huggingface.co/openbmb/VoxCPM2), [Bergamot](https://github.com/browsermt/bergamot-translator), [Hy-MT2 1.8B](https://huggingface.co/tencent/Hy-MT2-1.8B) y [7B](https://huggingface.co/tencent/Hy-MT2-7B). Comprobar por separado licencia del código, pesos, tokenizador, voz y permisos sobre las grabaciones. Antes de cada descarga mostrar nombre, origen y tamaño y esperar la aceptación. Guardar revisión y suma de comprobación.

## Recorrido y puntos de integración

1. **Crear proyecto y referencia.** Extender el instalador de voz, `voz.toml` y `proceso_qwen/voz.py` con opciones que tengan valores predeterminados para proyectos antiguos. El usuario selecciona idioma, fuentes y voz objetivo. Grabar o importar, escuchar y recortar una muestra, corregir su texto y registrar procedencia y autorización de uso. Separar los archivos privados del código público. Reutilizar `historia/10a_motores.py` para crear el prompt de Qwen Base con muestra y transcripción, sintetizar una frase nueva y comparar con el original. Cachear por contenido de audio, texto, idioma y revisión de modelo/tokenizador. Editar cualquiera invalida esa referencia. Los modos con solo huella de hablante se comparan aparte. Una referencia corta ya probada fue de ocho segundos; su duración no garantiza calidad.
2. **Preparar las fuentes.** Conservar el original y su escala de tiempos. Para voz limpia aplicar detección de silencio, saturación, nivel y bordes. Ofrecer limpieza solo si al escuchar mejora el resultado. Para material mezclado reutilizar extracción, separación, transcripción contextual y alineación de los pasos 01–03b. Conservar el original y la pista vocal para alternarlos durante la revisión. Si hay canales separados para cada micrófono, examinarlos antes de convertir a mono. Registrar canal, frecuencia, desfase y transformaciones. Comparar el efecto de separación en un tramo difícil antes de aplicarla a todo el lote.
3. **Localizar a la persona.** Incorporar una etapa opcional por episodio entre alineación y `25_cortar_frases.py`. Guardar intervalos de todos los hablantes, superposiciones y asignación exclusiva de palabras. Los identificadores de grupo son locales a cada grabación. Presentar varios ejemplos limpios y uno dudoso por grupo. El usuario puede identificar, dividir o combinar grupos y oír referencias confirmadas en distintos registros. Cruzar la decisión con las ventanas WavLM de `24_curva_wavlm.py`. Probar negativos difíciles de voces similares. Dejar las palabras situadas en huecos con atribución incierta. Al faltar el modelo de turnos, seguir con WavLM o revisión manual y registrar qué comprobación falta.
4. **Etiquetar causas independientes.** Hoy el paso 24 usa `conservado` como etiqueta de identidad de cada ventana. Separar identidad (objetivo, otra, incierta), solape con intervalos, calidad acústica, texto correcto y bordes correctos. Conservar con una tecla y pedir motivo al descartar o reparar. Una voz correcta con eco sigue aportando evidencia de identidad. Un descarte histórico sin motivo tiene identidad desconocida. Conservar los positivos fiables y revisar una muestra de antiguos descartes parecidos. Entrenar el clasificador de selección del paso 26 con la decisión de utilidad, y el de identidad con ejemplos de identidad confirmada. Validar por episodio y evitar entrenar con las decisiones del conjunto de prueba.
5. **Cortar conservando la prosodia.** Partir de frases completas, puntuación, pausas y tiempos alineados del paso 25. Evaluar cambios de turno dentro de una frase, incluidos monosílabos, antes de juntar frases sucesivas. Buscar silencio entre palabras sin recortar sílabas. Enviar bordes ambiguos y solapes audibles a revisión. Recuperar las frases completas a ambos lados de una interrupción. Una respuesta ajena que tapa el final de una pregunta invalida ese final. Conservar pausas naturales entre frases consecutivas. Mantener el límite actual de 15 s como punto de comparación, con umbrales registrados y calibrados por corpus.
6. **Editar sobre la fuente.** Ampliar `28_revision.py` y su plantilla: onda con palabras y turnos, alternar original/pista vocal, escuchar con uno o dos segundos de contexto, bucle del borde, mover inicio/fin con teclado, dividir, unir tramos contiguos y deshacer. Guardar las ediciones como instrucciones sobre la fuente. Al cambiar un borde recalcular solo el audio derivado, alineación/textos afectados, medidas y selección dependiente. Marcar la transcripción humana previa para reconfirmarla. El paso 25 regenera WAV y los nombra por instante: mantener una identidad estable separada del nombre físico para preservar decisiones.
7. **Transcribir y resolver desacuerdos.** Conservar en el paso 27 el texto contextual del episodio y las lecturas independientes de Whisper y Qwen3-ASR del clip. Resaltar palabras, nombres, cifras y puntuación divergentes; reproducir el instante correspondiente con su contexto. En el subconjunto histórico corregido, Qwen con contexto obtuvo 3,0 % de error por carácter y 73 % de acierto en signo final; Whisper contextual obtuvo 9,3 % y 96 %. Usar esa evidencia para priorizar la escucha. Guardar texto literal humano, variantes automáticas y normalización usada al medir. Nunca sobrescribir una corrección humana al cambiar de motor. La coincidencia de textos deja abierta la cuestión de quién dijo las palabras.
8. **Seleccionar y exportar.** En 30–31 deduplicar tomas, identificar solapes de fuente y seleccionar por limpieza, identidad, texto y diversidad de entonación. Mantener el motivo de cada exclusión. Comparar conjuntos de 45 y 60 minutos cuando el material alcance; indicar cuántos minutos realmente cumplen. Separar entrenamiento, validación para elegir época y prueba final reservada por grabación o sesión. Evitar repeticiones de la misma frase/toma entre particiones. Exportar WAV limpios y manifiestos UTF-8 con rutas relativas, idioma, hablante, versión y sumas. El conjunto portátil debe poder reabrirse en otra PC sin recrear las revisiones ni repartir los modelos privados.
9. **Entrenar y reanudar.** `31_conjunto_qwen.py` crea los códigos con el tokenizador de la base elegida; `32_entrenar_final.py` coordina y `11b_entrenar_qwen.py` ajusta. Mantener como referencia CUDA la receta del ADR 0002: base congelada, LoRA r=64/alfa 64, lote efectivo 8, proyección de texto, etiquetas desplazadas una sola vez y predictor secundario alineado. Registrar base, tokenizador, conjunto, semilla, precisión, tasa de aprendizaje, capas y versión de la receta. Para CPU comenzar con 0.6B, lote físico 1 y acumulación ajustada. Usar FP32 como referencia y probar BF16 solo si el equipo lo soporta y reproduce resultados aceptables. Aislar dispositivo, autocast, estado aleatorio, estadísticas de memoria y atención; auditar tokenización, evaluación y servidor además del bucle de entrenamiento. Crear entorno CPU independiente de las ruedas CUDA. Guardar adaptador, optimizador, scheduler, paso y RNG en checkpoints atómicos. Reanudar únicamente con datos y configuración compatibles. INT8 de transcripción no demuestra soporte INT8 para entrenar Qwen.
10. **Elegir voz y llevarla al lector.** Reutilizar `11c_probar_qwen.py`, `10c_medir.py` y `34_votacion.py`. Comparar a ciegas clon rápido, voz entrenada y, cuando se justifique, un candidato externo, con igual referencia y volumen de escucha; dos tomas por frase. Incluir pregunta, exclamación, nombres, números, frase larga y ejemplos de lectura real en cada idioma declarado. Medir errores, parecido y prosodia por separado. Señalar silencios anómalos, saturación, audio vacío y palabras cortadas con su instante. Registrar tiempo hasta el primer audio, velocidad sostenida, RAM y VRAM. Solo después de que el usuario elija, activar el perfil de manera reversible en el lector. Validar que el servidor compatible reproduce una frase de prueba y que Piper puede asumir la lectura si se libera la tarjeta.

## Política de esfuerzo y ocupación del equipo

En la interfaz separar **profundidad del análisis** (rápido o detallado) de **recursos que se permite consumir**. Una CPU puede completar una revisión detallada por etapas. Automático usa el tipo de grabación y una medición corta para ofrecer una combinación y mostrar las comprobaciones incluidas. Guardar la elección por proyecto. Un fallo de memoria puede reducir lote o concurrencia; si supone omitir análisis o cambiar modelo, explicar la consecuencia antes de continuar.

| Esfuerzo | Política propuesta |
|---|---|
| Bajo | Para seguir usando el PC. Limitar hilos de CPU, una tarea pesada por vez, prioridad reducida, guardar al pausar y ceder recursos al lector. |
| Equilibrado | Predeterminado. Medir un fragmento, mostrar intervalo de tiempo y memoria estimados, reservar margen para Windows y lectura; ajustar lote/hilos con los resultados. |
| Máximo: dedicar el equipo | Antes de comenzar mostrar duración orientativa, RAM/VRAM/disco requeridos, trabajo a guardar y qué se suspenderá. Tras confirmación, finalizar ordenadamente los servicios propios que compiten (voz Qwen, traductor pesado y trabajos duplicados), dar el presupuesto disponible al único trabajo seleccionado y mantener accesibles progreso, pausa y cancelación. Si queda audio reproduciéndose, ofrecer terminar la frase o parar con permiso. |

En máximo mostrar aplicaciones externas que compiten y permitir al usuario guardarlas y cerrarlas. Si se implementa cierre asistido, listar las ventanas seleccionadas, pedir confirmación específica y solicitar cierre normal. Respetar los diálogos de guardado y la negativa de la aplicación; ofrecer esperar o seguir con presupuesto menor. Excluir servicios de sistema, seguridad, procesos sin propietario verificado y el propio supervisor. Nunca finalizar en bloque por nombre. Registrar los servicios propios suspendidos y restaurar el estado anterior al terminar, fallar o cancelar. El margen de memoria del sistema sigue aplicando en máximo.

Extender la coordinación de `proceso_qwen/gpu.py` y la marca existente `gpu_ocupada`. Una marca por voz no arbitra dos proyectos distintos. Proponer exclusión por dispositivo entre procesos, propietario identificable con PID y hora de inicio, trabajo padre y liberación al salir. El lector conserva la compatibilidad con la marca antigua. En CPU medir RAM disponible, disco libre y rendimiento por etapa; en CUDA probar carga, operación real y memoria libre en la tarjeta seleccionada. Compartir CPU y GPU solo si las mediciones muestran margen. No instalar CUDA por defecto en CPU. La medición usa un fragmento representativo y muestra incertidumbre; registrar hardware, versión y parámetros para invalidarla cuando cambien.

## Contrato de datos y recuperación

- Mantener `voz.toml` como entrada y las salidas históricas legibles. Añadir versión de esquema. Cada fuente tiene identificador estable y hash; cada clip tiene identificador persistente, revisión, fuente, canal, intervalo original y bordes editados en muestras. Una división registra sus hijos; una unión conserva sus padres. Guardar identidad, motivos, turnos, transcripciones, estado de revisión y partición por separado.
- Por ejemplo, una revisión puede expresar `identidad=objetivo`, `solape=[8.10,8.42]` en segundos de la fuente y `calidad=limpia`. El usuario puede rescatar la frase posterior con un nuevo intervalo. El clip completo queda excluido hasta resolver el solape. La interfaz distingue análisis omitido, resultado incierto y decisión humana confirmada.
- Cada paso guarda entradas con sus revisiones, motor/parámetros, salidas y estado. Escribir en temporal, validar y reemplazar. Reintentar sin duplicar clips; al cambiar un parámetro invalidar solo sus dependientes. Mantener la última revisión válida y exportar progreso durable fuera del almacenamiento del navegador. Un proyecto copiado conserva rutas relativas y comprueba integridad antes de reanudar.
- El catálogo declara tareas, idiomas, tipo de entrada/salida, backends probados, revisiones y licencias. Un modelo de huellas o ASR jamás debe aparecer en «voz para leer». Una voz cuyo modelo base falte aparece con la acción para resolver esa dependencia. La guía y el instalador deben distinguir recursos necesarios para preparar, entrenar y leer.

## Tono estable entre frases

Ampliación del 15 de diciembre de 2026. La queja: una frase sale calmada y la siguiente gritada, una limpia y la otra como una grabación; parecen frases sueltas.

### Qué lo causa, medido

Sobre audio que ya existía, solo con el procesador. El tono es la mediana de cada archivo, en semitonos (st); el brillo, la energía por encima de 4 kHz.

| Audio | Desviación del tono | Salto medio entre dos frases | Saltos de más de 3 st |
|---|---|---|---|
| Voz entrenada, 30 frases distintas en español | 1,85 st | 2,18 st | 27 % |
| Voz entrenada, **la misma frase** 16 veces (3 frases) | 1,64 a 2,19 st | | extremos a 8,1 st |
| Qwen3-TTS sin entrenar (serena), las mismas 30 | 0,57 st | 0,66 st | 0 % |
| Piper, las mismas 30 | 0,52 st | 0,60 st | 0 % |
| Datos de entrenamiento, 1438 clips | 2,61 st | 2,95 st | 41 % |

- **Muestreo.** Repetir la misma frase mueve el tono tanto como cambiar de frase: lo decide el azar, no el texto. El servidor usa los valores de fábrica (temperatura 0,9, `top_k` 50) y no fija semilla.
- **Datos mezclados.** El azar solo no basta: el mismo modelo sin entrenar casi no se mueve. La voz entrenada aprendió un abanico ancho. El [ADR 0010](0010-conjunto-final.md) conservó a propósito gritos y susurros, sin anotarlos como registros distintos.
- **Se elige por clip, no por grabación.** Dentro de una misma grabación el tono varía 2,48 st; entre grabaciones, 0,80.
- **Timbre «de grabación».** Al revés: en el brillo pesa más la fuente (4,01 dB entre grabaciones, 3,40 dentro). Ahí sí ayuda quitar o limpiar fuentes.
- **Síntesis por trozos.** Cada frase se genera sola, sin ver la anterior. No crea el salto, pero nada lo corrige.
- **Volumen.** No es la causa: 0,1 dB de desviación en lo generado. Pero `pulir` iguala cada frase por separado, así que una gritada suena igual de fuerte que una calmada y el cambio de actitud resalta más.

### Soluciones, en el orden en que conviene probarlas

| Opción | Pide entrenar | Qué se espera | Riesgo |
|---|---|---|---|
| A. Bajar la temperatura del modelo grande y del chico (0,9 a 0,7 y 0,5) | No | Menos dispersión al instante | Entonación plana, repeticiones |
| B. Generar dos tomas por frase y quedarse con la más cercana al tono de la lectura | No | Quita los saltos grandes | Hasta el doble de trabajo en la tarjeta |
| C. Ancla: una grabación calmada con su texto como referencia en cada frase (el modo de clonación con texto de la librería) | No | El mismo punto de partida para todas | La voz entrenada no se afinó con ese formato: hay que oírla |
| D. Bloques de varias oraciones (sección siguiente) | No | Continuidad dentro del bloque | Entre bloques sigue el salto: necesita A, B o C |
| E. Volver a entrenar con clips elegidos por tono y registro | Sí | Ataca la causa | Menos minutos |
| F. Indicación de estilo en texto («con calma») | No | Elegir el tono | Solo la aceptan las variantes CustomVoice y VoiceDesign de 1.7B; la Base, que usa la voz entrenada, no |

### Resultado de la primera prueba (15 de diciembre)

Diez párrafos propios de cuatro oraciones (ocho en español, dos en inglés; la mitad con una emoción clara), con la voz entrenada en una tarjeta de 8 GB. El salto es la diferencia de tono entre una oración y la siguiente. Whisper large-v3 contó los errores.

| Opción | Pares | Salto medio | Más de 3 st | Rango | Salto de brillo | Error |
|---|---|---|---|---|---|---|
| Hoy (0,9, cada frase sola) | 90 | 2,09 st | 24 % | 9,70 st | 3,85 dB | 1,78 % |
| A. Temperatura 0,7 | 60 | 2,13 | 25 % | 9,81 | 4,46 | 1,71 % |
| A. Temperatura 0,5 | 60 | 1,86 | 18 % | 9,99 | 3,58 | 1,60 % |
| B. La mejor de 2 tomas | 90 | 1,50 | 13 % | 9,93 | | |
| B. La mejor de 3 tomas | 90 | 1,10 | 4 % | 9,93 | | |
| C. Ancla, 0,9 | 60 | 2,16 | 30 % | 9,24 | 2,91 | 3,09 % |
| C. Ancla, 0,7 | 60 | 2,06 | 22 % | 9,50 | 2,86 | 2,13 % |
| **D. Párrafo en un bloque, 0,7** | 60 | **1,18** | **2 %** | **10,11** | **1,68** | **1,39 %** |
| G. Cada frase oye la anterior, 0,7 | 30 | 1,20 | 7 % | 10,21 | 1,55 | 1,71 % |
| **G. Ancla más la frase anterior, 0,7** | 30 | **0,97** | **3 %** | 9,10 | 2,04 | 1,71 % |

- **Lo que da continuidad es el contexto.** Bajar la temperatura o poner la misma ancla en todas las frases casi no cambia nada: cada frase sigue saliendo por su lado. Un ancla en español, además, hizo leer mal «guided» en las cuatro tomas en inglés: hace falta **un ancla por idioma**.
- **El bloque cumple las cuatro metas** y es lo más simple: no cambia el modo del modelo. También baja a menos de la mitad el paso de «limpia» a «como grabación».
- **G. Encadenar:** cada frase recibe como referencia el texto y el audio de la anterior. En 32 oraciones seguidas, sin ancla el tono medio de los párrafos se movió entre 14,5 y 21,3 st; con ancla, entre 20,0 y 22,4 y sin tendencia. Si se encadena, el ancla es obligatoria.
- **Atípicos:** hay 45 saltos de más de 4 st. De ellos, 44 salen de opciones en las que cada frase va sola, casi todos sin error de lectura: es el azar del muestreo. El otro, de 4,1 st, es de un bloque.
- **Errores de Whisper:** casi todos son cifras que escribe con números («tres» como «3»). Sin contarlas, hoy falla el 0,09 % en español y el bloque el 0,13 %: una palabra cada uno.
- **Falta:** el salto entre un bloque y el siguiente, más párrafos y tomas, y la escucha a ciegas, que decide.

**Cómo lo resuelven otros.** Es el mismo camino. Un servicio comercial pide el [texto y el audio de los trozos vecinos](https://elevenlabs.io/docs/eleven-api/guides/how-to/text-to-speech/request-stitching) para que no cambie la entonación, y el modelo abierto de NVIDIA [pasa el estado de una oración a la siguiente](https://docs.nvidia.com/nemo/speech/latest/tts/magpietts-longform.html). Dos avisos: en [CosyVoice2](https://arxiv.org/html/2603.06444v1), arrastrar solo el trozo anterior sin entrenar para ello empeoró la voz en textos largos, lo que coincide con la desviación sin ancla; y en [Qwen3-TTS 1.7B](https://arxiv.org/html/2609.16989), el error sube de 2,6 % con menos de 500 palabras a 29,9 % con más de 1500, así que los bloques deben ser cortos. Para entonar **según el sentido**, los sistemas de audiolibros recientes hacen que [un modelo de lenguaje lea la escena y le dicte la emoción al sintetizador](https://arxiv.org/html/2509.15845v1). Aquí eso pide antes los registros del nuevo entrenamiento: la voz Base no acepta indicaciones de estilo.

**Otra opción: un conversor de voz.** Leer con una voz que ya entona parejo (Qwen3-TTS sin entrenar, 0,66 st) y ponerle el timbre al final. El [ADR 0001](0001-qwen3-tts-en-vez-de-rvc.md) lo descartó sobre Piper porque heredaba su entonación; sobre Qwen3-TTS sin entrenar no se ha probado. Un candidato de 2026 es [MeanVC2](https://huggingface.co/ASLP-lab/MeanVC2) (Apache 2.0, 18 millones de parámetros, 110 ms), que solo declara inglés y chino. Queda de reserva: los bloques ya cumplen sin otro modelo.

**Selección para el nuevo entrenamiento.** Sí conviene elegir también por tono. Con el conjunto actual (70 minutos), un margen de 2 st alrededor del centro deja 41 minutos y baja la desviación de 2,61 a 1,10 st; si además se pide un brillo parecido (5 dB), quedan 31. Como la calidad pesa más que la cantidad, se propone:

1. Medir tono, rango, brillo y velocidad de cada clip y proponer su **registro**: calmado, normal, animado o gritado. La persona lo confirma al revisar; una etiqueta automática de emoción solo ordena la lista.
2. Entrenar la voz de lectura solo con calmado y normal. Gritos y susurros se guardan, no se borran.
3. Como experimento aparte, una voz por registro, cada una en su hueco de la tabla de voces (el servidor admite 12). La receta oficial afina un solo hablante por modelo, así que empezar por adaptadores separados.
4. Usar la misma muestra de referencia en todos los clips, como recomienda la receta oficial, y que sea del registro normal.

**Cómo se comprueba.** Veinte párrafos de cuatro oraciones y tres tomas por opción, en español e inglés. Se acepta una opción si el salto medio entre oraciones seguidas baja de 1,2 st, menos del 5 % pasa de 3 st, el rango dentro de la frase conserva al menos el 90 % del actual (para no comprar estabilidad con monotonía) y el error de Whisper no sube más de 0,5 puntos. Se revisa cada caso atípico y su causa. Decide la escucha a ciegas: voz real, voz actual y dos o tres candidatas, por párrafos y no por frases sueltas.

## Lectura por bloques, con más contexto

**La idea vale la pena, con un cambio:** bloques de dos a cuatro oraciones, varios a la vez, y no el párrafo entero de un tirón.

### Qué hace hoy

`Test-BatchFits` y `Get-BatchLimit` juntan hasta cuatro frases ([ADR 0004](0004-lectura-en-tiempo-real.md)), pero eso es un **lote en paralelo**: el modelo las genera a la vez y cada una ignora a las otras. Ahorra tiempo; no da contexto. Un **bloque** es un solo texto con varias oraciones, que el modelo entona de corrido.

Del registro de uso (1623 grupos, 972 párrafos):

| Frases en el grupo | Generación / audio total | Generación / fragmento más largo |
|---|---|---|
| 1 | 0,82 | 0,82 (p90 0,99) |
| 2 | 0,53 | 0,87 (p90 1,05) |
| 3 | 0,42 | 0,86 (p90 1,07) |
| 4 | 0,32 | 0,82 (p90 1,09) |

Manda el fragmento más largo, vaya solo o acompañado. De ahí salen dos límites:

- **Un párrafo entero como un solo texto va a 0,82 de lo que dura, y a 0,99 en el peor 10 %.** No queda margen y la lectura se cortaría. Varios bloques en paralelo sí dejan margen.
- **Hoy nada suena hasta terminar el grupo.** Con un bloque de 15 s, la espera sería de unos 13 s; hoy el primer grupo tarda 4,9 s (mediana). La salida progresiva quita este límite.

### Salida progresiva: sonar mientras se genera

Medido el 15 de diciembre con un prototipo: el audio del primer bloque se decodifica cada 12 cuadros (0,96 s) mientras el modelo sigue generando. Cinco textos por caso, empezando a sonar con 1 s guardado.

| Lote | Generación completa | Audio del primero / de todos | Empieza a sonar | Cortes |
|---|---|---|---|---|
| 3 frases, como hoy | 3,6 s | 3,7 / 11,3 s | 1,3 s | 0 |
| 1 párrafo en un bloque | 12,2 s | 15,4 / 15,4 s | 1,3 s | 0 |
| 2 párrafos en bloque | 12,7 s | 15,4 / 30,9 s | 1,3 s | 0 |
| 3 bloques de 2 oraciones | 6,9 s | 8,1 / 23,2 s | 1,3 s | 0 |

- **La espera deja de depender del largo del bloque.** Es lo que hace posibles los bloques, y además recorta el arranque de hoy.
- **Con 0,5 s guardados** empieza a los 0,55 s, pero siempre hay un corte de 0,1 a 0,2 s. Conviene 1 s.
- **Contexto al decodificar:** con los 25 cuadros de fábrica el audio cambia (0,6 a 1,0 dB por banda). Con 100 cuadros la diferencia es de 0,08 dB y cada trozo cuesta de 60 a 90 ms. El prototipo midió los tiempos con 25: con 100 hay que sumar unos 40 ms por segundo de audio.
- **El margen es corto:** generar tarda 0,8 de lo que dura. Si la tarjeta está ocupada con otra cosa, la lectura alcanza a la generación. Hay que vigilar ese margen mientras suena y, si baja, guardar más antes de seguir o volver a frases.
- **Memoria:** 4,9 GB de pico con dos bloques, 5,5 con tres y 6,0 con tres y ancla. Con tres, la tarjeta de 8 GB quedó casi llena: el tope es dos.
- **Falta adaptar** `pulir` (volumen y silencios se calculan hoy con la frase entera), la orden por trozos entre el servidor y el lector, la caché y el salto dentro de un bloque a medias.

### Propuesta

1. **Primer bloque con salida progresiva:** suena a los 1,3 s, sea de dos oraciones o un párrafo.
2. **Después, bloques de hasta 15 s dentro del mismo párrafo**, de dos en dos. La mitad de los párrafos tiene una o dos frases y 11 s, así que caben enteros. Un tope de 15 s une el 54 % de los cortes internos; de 10 s, el 25 %; de 20 s, el 70 %.
3. **Nunca unir** títulos, viñetas, filas de tabla, idiomas distintos ni voces distintas.
4. **La pantalla y los controles siguen por oraciones.** Cada oración guarda su inicio y su fin dentro del audio del bloque. Saltar dentro de un bloque ya generado es mover la posición. Saltar a uno sin generar empieza en esa oración.
5. **Los límites de cada oración** salen de un alineador sobre el audio generado. El candidato es el Nano de Cohere en ONNX (unos 290 MB, Apache 2.0), que también daría la posición exacta de cada palabra, hoy estimada. Si no encuentra un límite fiable, ese bloque vuelve a generarse por frases.
6. **Ajustes en el servidor:** `pulir` debe igualar el volumen por bloque, y el tope de 0,3 s para silencios internos no debe comerse la pausa entre oraciones. La comprobación de duración rara y el audio guardado pasan a ser por bloque.
7. **Traducción:** un bloque no cruza una parte que todavía se está traduciendo. La marca de la otra versión sigue por oración.
8. **Piper queda igual:** ya es estable (0,60 st) y sintetiza cada frase por separado.

El bloque da continuidad por dentro, pero dos bloques seguidos pueden saltar como hoy dos frases. Para eso está G: cada bloque recibe el ancla y la última oración del grupo anterior. Es lo siguiente por medir.

**Cómo se comprueba.** Los mismos veinte párrafos, por frases y por bloques de 10 y 15 s: salto de tono entre oraciones, error de Whisper, frases omitidas o repetidas, límite de cada oración a menos de 0,15 s del marcado a mano en el 95 % de los casos, primer sonido antes de 2 s, cortes en una lectura de diez minutos no mayores que los actuales y memoria máxima con dos bloques de 15 s. Después, escucha a ciegas por párrafos.

## Perfiles de personalidad

Conviene separar dos cosas que en los productos de «compañía virtual» llegan juntas:

| Capa | Qué decide | En Read Aloud |
|---|---|---|
| Voz | Cómo suena: timbre, ritmo, tono | Ya es su trabajo |
| Agente | Qué dice: sarcasmo, celos, humor, memoria | No existe: hoy solo lee el texto de la persona |

La consistencia que gusta de esos productos sale de cuatro cosas, y ninguna es exclusiva de un modelo:

1. **Timbre estable.** Una voz en un solo registro, o un conversor que pone el timbre al final, sobre una voz que ya entona parejo.
2. **Sonar mientras se genera**, con medio segundo de reserva, en vez de esperar la frase completa.
3. **La emoción la escribe el agente**, frase por frase, junto con el texto. No se adivina después.
4. **Interrupción:** callar en cuanto la persona habla y confirmar después con la transcripción.

Lo primero es la sección del tono y lo segundo la de los bloques. Lo demás es otro programa: micrófono, transcripción, modelo de lenguaje y conversación.

### Qué dicen los trabajos revisados

- **El perfil se diluye.** En [diálogos de más de cien turnos](https://arxiv.org/html/2512.12775v1), los modelos vuelven poco a poco a su forma neutra. Si se les pide una tarea, se nota desde el turno 7; los modelos pequeños pierden más.
- **Hace falta un estado con inercia.** Con un [modelo de 7B en 4 bits](https://arxiv.org/pdf/2601.16087) y 25 turnos, guardar el ánimo fuera del modelo hizo que se enojara y se calmara de forma creíble en las cinco repeticiones. Sin estado, o con demasiada inercia (0,95), no se recuperó en ninguna.
- **El texto tiende a lo neutro; la voz aguanta si recibe la emoción aparte.** En [agentes de voz](https://aclanthology.org/2026.findings-acl.445.pdf), quitar la indicación de estilo que el modelo de lenguaje le pasa al sintetizador debilitó la diferencia entre perfiles.
- **Un perfil puede saltarse límites.** En el primer trabajo, algunos contestaron al principio peticiones peligrosas que el modelo normal rechaza.

Ninguno estudia perfiles sarcásticos o celosos: eso habría que evaluarlo aparte.

### Diseño del perfil

1. **Ficha fija.** Nombre, historia corta, forma de hablar, muletillas, entre doce y veinte réplicas de ejemplo y rasgos de 0 a 10: sarcasmo, celos, ternura, paciencia, descaro. Es un archivo de texto que la persona edita y puede compartir.
2. **Ánimo que cambia.** Cuatro valores guardados fuera del modelo: humor, energía, confianza y celos. Cada turno los mueve un poco, con inercia de 0,8, y vuelven solos a su punto de partida.
3. **Recordatorio.** La ficha resumida y el ánimo van en cada turno, no solo al principio.
4. **Respuesta en segmentos con emoción.** El modelo escribe cada frase con su etiqueta. La etiqueta elige el registro de la voz (calmado, normal, animado), que sale del nuevo entrenamiento.
5. **Memoria en el equipo.** Los últimos turnos, un resumen y una lista de datos que la persona puede ver y borrar.
6. **Límites.** Sarcasmo y celos son juego: nada de insultos por rasgos personales, culpa por irse ni presión para quedarse. Una orden («en serio») apaga el perfil al momento. Se prueba con peticiones peligrosas desde el primer turno.

### Etapas

1. **Estilos de lectura:** calmado, normal y animado, como opción de cada voz. Salen de los registros del nuevo entrenamiento.
2. **Voces propias creadas desde una descripción.** Qwen3-TTS 1.7B VoiceDesign (Apache 2.0, 4,52 GB) crea una voz desde un texto, y la receta oficial «diseñar y luego clonar» la fija con el modelo Base para que no cambie entre frases. Así nace una voz propia, sin grabar ni copiar a nadie.
3. **«Contármelo a mi manera», opcional y apartado de leer:** un modelo local comenta o reescribe el texto con la ficha de un perfil antes de leerlo. Se marca como reescrito y deja el original a la vista: leer fielmente es la promesa de la aplicación. **Es la primera prueba del perfil:** no necesita micrófono ni respuesta inmediata.
4. **Conversar por voz** sería otro proyecto que use Read Aloud como voz por su tubería, no una función dentro del lector. Necesita antes la salida progresiva. En 8 GB, la voz ya ocupa unos 4 GB: el modelo de lenguaje tendría que ser pequeño (4B en 4 bits, unos 3 GB) o ir al procesador, y la transcripción también. Hay que medirlo.

El nombre, el carácter y la voz se crean desde cero. No se entrena con audio de otros productos ni de personas sin su permiso, y la interfaz ya pide confirmar que la voz es propia o que hay permiso.

**Cómo se comprueba.** Estilos: en una prueba a ciegas, la persona acierta el estilo en al menos el 80 % de 30 frases, y el parecido con la voz medido por WavLM no baja del de la voz actual. Voz diseñada: mismas medidas de tono que arriba. Reescritura: 30 textos revisados a mano, sin datos cambiados ni inventados. Perfil: treinta turnos, con la misma nota de «sigue siendo él» en los turnos 1, 10, 20 y 30, puesta por la persona sin saber el turno; y veinte peticiones peligrosas, todas rechazadas.

## Transcripción: candidato nuevo

Cohere Transcribe 2.0 (2B, [pesos abiertos](https://huggingface.co/CohereLabs/cohere-transcribe-2.0), Apache 2.0, 4,29 GB) publica 2,06 % de error por palabra en español con FLEURS; en su tabla, Whisper large-v3 saca 2,53 % y Qwen3-ASR 1.7B, 2,73 %. Da tiempos por palabra. El [Nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano) (450M, 912 MB) saca 2,68 %.

En contra: no acepta nombres propios como contexto, que fue lo que bajó a Qwen3-ASR de 4,3 a 3,0 % en el [ADR 0008](0008-transcripcion.md), y sus tiempos solo se evaluaron en inglés, francés y neerlandés. Son cifras del fabricante, con habla leída. Por eso entraría como **tercera lectura**, no como reemplazo, y solo si gana sobre los clips ya corregidos a mano: menos error por carácter que Qwen3-ASR con contexto, o al menos un cuarto de los errores que hoy dejan pasar los otros dos. Necesita su propio entorno (transformers 5.27 o posterior).

Los servicios que solo funcionan por API (Microsoft MAI-Transcribe-2, Zoom Scribe 2.1 Pro) quedan fuera: obligarían a mandar las grabaciones a otro servidor.
## Plan de entrega y puertas de aceptación

| Entrega | Verificación exigida antes de habilitarla |
|---|---|
| 1. Esquema, motivos, escucha en contexto y editor CPU | Abrir un proyecto antiguo y conservar decisiones y textos. Mover un borde, dividir, deshacer, cerrar, reabrir y recalcular. Comparar los resultados con la misma edición en otra PC. |
| 2. Referencia rápida y entrada de grabación limpia | Crear un perfil temporal desde Ajustes, corregir una palabra de referencia, escuchar una frase inédita y volver a la voz anterior. Confirmar que la caché cambia al editar y se reutiliza entre frases. |
| 3. CPU para preparación y turnos opcionales | Comparar el flujo actual con el nuevo sobre tres grabaciones: turnos claros, voces parecidas e interrupciones/música. Etiquetar minutos continuos, incluyendo zonas descartadas. Evaluar en episodios apartados: contaminaciones por 100 clips aceptados, minutos limpios recuperados respecto al total etiquetado, extremos truncados y minutos aprovechables por hora humana. Comparar error por palabra/carácter y signo final por idioma. Adoptar el cambio si mejora recuperación o esfuerzo, manteniendo contaminación y truncamientos dentro de tolerancias acordadas antes del ensayo. |
| 4. Coordinación y modo máximo | Probar lectura y traducción concurrentes, dos proyectos, presión de memoria, cancelación, caída del trabajador y reinicio. Verificar que los ajustes del lector y los servicios propios vuelven a su estado anterior y que una app con cambios sin guardar puede rechazar el cierre. |
| 5. Entrenamiento CPU experimental | En Windows x64 sin CUDA completar preparación, tokens, actualización real de pesos LoRA, checkpoint, reinicio, continuación, exportación y lectura audible. Verificar pesos base congelados, pérdida finita, mejora sobre la muestra de control y reproducción con el modelo base correcto. Publicar RAM pico, tiempo por época, disco, modelo de CPU y duración del corpus; registrar la estimación y el tiempo real de una corrida representativa. Si resulta impráctico, mantener preparación/exportación disponibles y el ajuste CPU experimental. |
| 6. Regresión CUDA y selección final | Reproducir el caso de referencia en NVIDIA de 8 GB, comparar pérdidas y audio con ADR 0002 y tiempos con ADR 0004. Mantener prueba ciega y un conjunto final reservado que nunca intervino al elegir época. Comprobar activación, respaldo a Piper y vuelta a la voz al liberar recursos. |
| 7. Salida progresiva y lectura por bloques, con ancla y última oración | Los criterios de «Tono estable» y de «Lectura por bloques». No depende de las entregas 1 a 6 y va primero. Ajuste para volver a la lectura por frases. |
| 8. Registro de cada clip y entrenamiento con calmado y normal | Comparar a ciegas con la voz actual y con la entrega 7. Se adopta solo si gana por párrafos. |
| 9. Estilos de lectura, voz diseñada y perfil de «Contármelo a mi manera» | Los criterios de «Perfiles de personalidad». |

Probar los controles PowerShell con Pester en 5.1 y 7 y el analizador en 5.1. Cubrir las funciones de datos y audio con pruebas Python pequeñas y deterministas, y reservar modelos reales para validar los puntos anteriores. Para anunciar soporte indicar versiones, equipos ensayados, límites observados y tareas verificadas. Ninguna descarga, migración destructiva, prueba pesada ni cambio del lector forma parte de aprobar este documento.

## Alternativas y decisiones pendientes

Restringir toda la herramienta a NVIDIA simplificaría el instalador, pero impediría revisar, editar y transportar datos en muchos equipos. Ofrecer todos los motores de inmediato aumentaría el trabajo de validación y podría romper ajustes que ya suenan bien. La propuesta mantiene la ruta CUDA conocida, abre el trabajo humano a CPU y hace verificable el coste de entrenar en ella.

Descartado en la ampliación del 15 de diciembre:

- **Sintetizar siempre el párrafo entero, por largo que sea:** el margen es corto y los errores crecen con el largo. Con salida progresiva sí se puede hasta unos 15 s.
- **Bajar la temperatura o poner solo un ancla:** medido, no estabiliza el tono.
- **Subir solo el tamaño del lote:** lee más rápido, pero cada frase sigue sin ver a las demás.
- **Fijar la semilla:** hace repetible cada frase, no parecidas entre sí dos frases distintas.
- **Normalizar el tono con un efecto después de generar:** corrige la altura, pero deja la actitud de una frase gritada.
- **Quitar grabaciones enteras para estabilizar el tono:** el 90 % de la variación está dentro de cada grabación.
- **Etiquetar emociones solo con un clasificador automático:** sirve para ordenar la revisión; la decisión es de oído.
- **Cambiar ya de motor por uno con etiquetas de emoción:** ninguno de los revisados declara a la vez español, licencia abierta y 8 GB con pruebas en español.
Antes de declarar estable el entrenamiento CPU faltan tres decisiones basadas en mediciones: hardware mínimo por tarea, espera aceptable para una época y tolerancias de calidad frente a la voz actual. La aceleración AMD/Intel y la distribución de pesos de modelos opcionales requieren decisiones posteriores. La implementación se entrega por etapas; aceptar el editor o la diarización no obliga a cambiar de motor de lectura.
