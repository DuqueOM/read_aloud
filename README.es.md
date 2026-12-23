<img src="iconos/yomika-voice.svg" width="96" alt="">

# Yomika-Voice

**by DuqueOM** · antes Read Aloud

[English](README.md) · Español

**Selecciona un texto, pulsa un atajo y escúchalo.** Yomika-Voice lee en español e inglés en tu PC Windows, incluso cuando los dos idiomas aparecen en el mismo documento.

**[Descargar para Windows](https://github.com/DuqueOM/yomika-voice/releases/latest)** · [Guía de uso](docs/guia.md) · [Ver la demo](docs/media/demo.mp4)

Gratis · Windows 10 u 11 de 64 bits · La lectura básica funciona sin cuenta y sin tarjeta gráfica dedicada

![Se lee una selección con la frase y la palabra resaltadas y después una traducción con el original debajo](docs/media/demo.gif)

## Qué puedes hacer

- **Escucha mientras trabajas.** Selecciona un párrafo en el navegador, pulsa Ctrl+Alt+V y vuelve a tus apuntes.
- **Combina idiomas.** Prueba con «La próxima reunión empieza a las diez. The next meeting starts at ten». La voz cambia con el idioma.
- **Escucha una traducción.** Selecciona un correo en inglés y pulsa Ctrl+Alt+T. Escúchalo en español con el original debajo o activa los subtítulos para oír el inglés.
- **Abre textos largos.** Empiezan a sonar mientras se prepara el resto, y puedes saltar a una parte que aún no está lista.
- **Elige cuánto usa del equipo.** Los perfiles limitan la memoria y la tarjeta gráfica sin cambiar tus ajustes.
- **Aprende una expresión.** Haz Ctrl+clic en una palabra del panel para buscarla. Guarda palabras en un archivo CSV para Anki.

## Cómo empezar

1. Abre la [última versión](https://github.com/DuqueOM/yomika-voice/releases/latest) y elige `Yomika-Voice-Setup-<versión>.exe` en **Assets**.
2. Ejecuta el instalador. Descarga las voces y te ofrece instalar la traducción y el diccionario. Busca el icono junto al reloj.
3. Selecciona texto en una aplicación que permita copiarlo y pulsa **Ctrl+Alt+V**. No hace falta copiarlo antes.

## Atajos de teclado

| Acción | Atajo predeterminado |
|---|---|
| Leer la selección | Ctrl+Alt+V |
| Traducir y leer | Ctrl+Alt+T |
| Pausar o continuar | Ctrl+Alt+P |
| Detener | Ctrl+Alt+X |
| Retroceder o avanzar 10 segundos | Ctrl+Alt+, o Ctrl+Alt+. |
| Acelerar o reducir la velocidad | Ctrl+Alt+R o Ctrl+Alt+L |

Puedes cambiarlos en **Ajustes → Atajos de teclado**.

## Privacidad

La lectura y la traducción se procesan en tu equipo. El texto seleccionado no se envía a un servicio de traducción o de voz. La app usa internet para descargar componentes y buscar actualizaciones en GitHub. La actualización automática viene activada y se puede apagar. [Qué se conecta y cuándo](docs/privacidad.md). Revisa el diagnóstico antes de compartirlo.

## Sigue el texto

![Panel con la traducción arriba y la frase original debajo](docs/media/traduccion.png)

Haz clic en una frase para saltar a ella. La palabra resaltada se calcula a partir de la duración del audio y puede adelantarse o retrasarse una palabra.

## Preguntas frecuentes

**¿Por qué aparece un aviso de Windows?** El instalador no está firmado. Comprueba el origen y compara la suma SHA-256 del archivo con la de esa versión. [Detalles de instalación](docs/guia.md#1-instalarlo).

**¿Necesito una tarjeta gráfica?** Piper usa el procesador. Kokoro también funciona en CPU en equipos compatibles. Las voces de alta calidad y las personalizadas de Qwen requieren una NVIDIA con al menos 8 GB de memoria gráfica.

**¿Qué idiomas hay?** Español e inglés. Francés, alemán, portugués e italiano son demostraciones opcionales que todavía no han revisado hablantes de esos idiomas.

**¿Cómo lo desinstalo?** En Configuración de Windows → Aplicaciones, busca Yomika-Voice y elige Desinstalar. Puedes conservar tus ajustes y tu diccionario.

## Ayuda y créditos

[Guía de uso](docs/guia.md) · [Referencia técnica y desarrollo](docs/referencia.md) · [Comunicar un problema](https://github.com/DuqueOM/yomika-voice/issues)

[Créditos y licencias de componentes](docs/referencia.md#créditos-y-licencia) · [Apache 2.0](LICENSE) · [Avisos](NOTICE)
