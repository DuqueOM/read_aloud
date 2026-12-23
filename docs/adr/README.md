# Registro de decisiones

Cada archivo es un ADR (*Architecture Decision Record*): una decisión
importante, el problema que resolvía, las alternativas que se probaron y lo que
implica. Sirven para entender por qué el proyecto es como es sin tener que
repetir los experimentos. Si una decisión cambia, se escribe un ADR nuevo que
reemplaza al anterior y se marca el viejo como reemplazado.

Casi todas son de la voz personalizada, hecha entre octubre de 2026 y hoy con
una voz de prueba tomada de distintos videos para uso personal; la 0015 es
del reproductor; la 0016, de la traducción, y la 0017, del diccionario. Las cifras son de esas pruebas, en una RTX 5070
Laptop de 8 GB.

| ADR | Decisión | Estado |
|---|---|---|
| [0001](0001-qwen3-tts-en-vez-de-rvc.md) | Qwen3-TTS afinado en vez de Piper con conversión RVC | Aceptada |
| [0002](0002-lora-y-correcciones-a-la-receta.md) | Afinar con LoRA, corrigiendo tres errores de la receta oficial | Aceptada |
| [0003](0003-elegir-la-epoca.md) | Elegir la época por la validación y a ciegas, de oído | Aceptada |
| [0004](0004-lectura-en-tiempo-real.md) | Leer en tiempo real: LoRA fundido, CUDA graph y frases en grupo | Aceptada |
| [0005](0005-motor-automatico-y-tarjeta-compartida.md) | Motor automático con respaldo a Piper, y la tarjeta compartida | Aceptada |
| [0006](0006-clips-de-frases-completas.md) | Cortar por frases completas, no por palabras | Aceptada |
| [0007](0007-reconocer-la-voz-con-wavlm.md) | Reconocer la voz con WavLM y las decisiones del usuario | Aceptada |
| [0008](0008-transcripcion.md) | Whisper en la tarjeta a media precisión, y una segunda lectura con Qwen3-ASR | Aceptada |
| [0009](0009-limpieza-del-audio.md) | Quitar el eco, pero no "mejorar" la voz | Aceptada |
| [0010](0010-conjunto-final.md) | Entrenar con los 60 mejores minutos | Aceptada |
| [0011](0011-recargar-qwen-y-reposo.md) | Volver a cargar Qwen en cuanto la tarjeta queda libre, y un reposo sin sondeo | Aceptada |
| [0012](0012-quinta-ronda-y-votacion.md) | Votar a ciegas con dos tomas por voz, y probar en uso la voz de los 45 mejores minutos | Aceptada |
| [0013](0013-uv-lock.md) | Un pyproject.toml y un uv.lock para los tres entornos | Aceptada |
| [0014](0014-proceso-para-cualquier-voz.md) | Un solo proceso para cualquier voz: voz.toml y la validación elegida por el proceso | Aceptada |
| [0015](0015-panel-de-ajustes.md) | Panel de ajustes en el reproductor, guardado aparte de settings.psd1, y dos modos de rendimiento | Aceptada |
| [0016](0016-traduccion-local.md) | Traducción local en dos niveles y una prioridad para la tarjeta gráfica | Aceptada |
| [0017](0017-diccionario-en-el-panel.md) | Diccionario en el panel con Open English WordNet y WikDict, sin conexión | Aceptada |
| [0018](0018-paquetes-de-idiomas.md) | Paquetes de idiomas: más idiomas para la voz, la traducción y el diccionario | Aceptada |
| [0019](0019-preparar-y-entrenar-una-voz-local.md) | Preparar, probar y entrenar una voz local en Windows con CPU o NVIDIA CUDA; tono estable, lectura por bloques y personalidades | Propuesta |
| [0020](0020-voz-kokoro-sin-tarjeta.md) | Kokoro como voz básica donde el equipo la genera con holgura, con Piper siempre de respaldo | Aceptada |
| [0021](0021-lectura-por-bloques.md) | Leer por bloques con una misma ancla, para que el tono no salte entre frases | Aceptada |
| [0022](0022-perfiles-del-equipo.md) | Perfiles del equipo (automático, limitado, equilibrado y máximo), una sola voz por lectura y muestra corta | Propuesta |
| [0023](0023-generacion-anticipada.md) | Generación anticipada: cuánto audio se prepara por delante de la posición actual | Propuesta |
| [0024](0024-nombre-y-marca.md) | La app se llama Yomika-Voice: qué cambia de nombre y qué no | Aceptada |
