# Yomika-Voice 1.11.0-rc.14 para evaluación local

Esta copia usa Piper con Claude en español y Lessac en inglés. Traduce entre ambos idiomas con Bergamot. Tiene su propio proceso, ajustes, registros y caché. Los atajos globales siguen perteneciendo a la versión habitual. No instala accesos de inicio ni busca actualizaciones. La separación de datos no bloquea la red del sistema.

## Audio continuo

ContinuousAudio viene activado. Toda la lectura suena como una sola señal, sin cambiar de archivo entre frases, y en una pausa larga conserva el punto exacto. Si el dispositivo falla, sigue en la misma frase con el reproductor de archivos. No modifica la voz ni elimina silencios, risas o respiraciones. La señal está medida en Windows y escuchada por una persona.

## Uso

1. Copia un texto y abre **Leer portapapeles.vbs**. La candidata arranca sola. No uses el atajo de la versión habitual.
2. Para traducir un texto copiado, abre **Traducir portapapeles.vbs**. Comprueba el orden de las frases contra el original.
3. Usa el panel, **Pausa o continuar.vbs** o **Detener.vbs**. Abre **abrir_ajustes_read_aloud.vbs** para revisar voces y dimensiones. Los controles de instalación y actualización están limitados.
4. Abre **cerrar_read_aloud.vbs** para salir de la candidata. Para volver al lector habitual basta con usarlo como siempre.

## Qué observar

- ¿Se oye una pausa entre «que» y «conviene» al leer «Avancé en cuatro hitos, corregí varios fallos y llegué a una decisión funcional que conviene que tomes antes de integrar la traducción»?
- Comprueba «del 10 % al 15 %», «5–8 km» y «$20–$30». Anota si falta un extremo o cambia el sentido.
- Revisa si los nombres de las voces se ven completos y si los indicadores de pausa y posición coinciden con lo que escuchas.

- Cambia de altavoces a audífonos durante una lectura. Debe seguir en la misma frase.
- Pausa más de un minuto y continúa. Debe seguir donde calló.
- Lee un documento de más de 50 páginas. Debe sonar en uno o dos segundos.
- Pulsa avanzar varias veces seguidas. Debe avanzar todas, aunque aún no haya audio.
- En Ajustes, Modelos y equipo, cambia el perfil y la generación anticipada durante una lectura. No debe cortarse.

La prueba de Piper no valida las voces personalizadas de Qwen. No distribuir esta copia con los recursos locales. Los archivos generados en runtime y tmp pueden contener datos de lectura.
