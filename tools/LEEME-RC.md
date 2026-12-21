# Read Aloud 1.11.0-rc.3 para evaluación local

Esta copia usa Piper con Claude en español y Lessac en inglés. Traduce entre ambos idiomas con Bergamot. Tiene su propio proceso, ajustes, registros y caché. Los atajos globales siguen perteneciendo a la versión habitual. No instala accesos de inicio ni busca actualizaciones. La separación de datos no bloquea la red del sistema.

## Precarga de audio

La candidata activa PcmPreload. Con varias frases listas, prepara grupos de dos a cuatro archivos PCM16 compatibles en la carpeta temporal de esta copia. Al saltar se conserva el WAV individual. No modifica la voz ni elimina silencios, risas o respiraciones. El límite es 1,5 MiB por grupo y 32 MiB por lectura. Si faltan frases o el formato cambia, se mantiene la reproducción individual. El objetivo es reducir las aperturas de archivo y conservar el reloj de cada frase. Sigue pendiente comprobar el sonido en Windows.

## Uso

1. Copia un texto y abre **Leer portapapeles.vbs**. La candidata arranca sola. No uses el atajo de la versión habitual.
2. Para traducir un texto copiado, abre **Traducir portapapeles.vbs**. Comprueba el orden de las frases contra el original.
3. Usa el panel, **Pausa o continuar.vbs** o **Detener.vbs**. Abre **abrir_ajustes_read_aloud.vbs** para revisar voces y dimensiones. Los controles de instalación y actualización están limitados.
4. Abre **cerrar_read_aloud.vbs** para salir de la candidata. Para volver al lector habitual basta con usarlo como siempre.

## Qué observar

- ¿Se oye una pausa entre «que» y «conviene» al leer «Avancé en cuatro hitos, corregí varios fallos y llegué a una decisión funcional que conviene que tomes antes de integrar la traducción»?
- Comprueba «del 10 % al 15 %», «5–8 km» y «$20–$30». Anota si falta un extremo o cambia el sentido.
- Revisa si los nombres de las voces se ven completos y si los indicadores de pausa y posición coinciden con lo que escuchas.

La prueba de Piper no valida las voces personalizadas de Qwen, el cambio involuntario de hablante ni la pausa física de 62 segundos. Esas comprobaciones se reservan para un entorno sin salida a Internet. No distribuir esta copia con los recursos locales. Los archivos generados en runtime y tmp pueden contener datos de lectura.
