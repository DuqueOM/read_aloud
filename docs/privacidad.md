# Privacidad y conexiones de Yomika-Voice

[English](privacy.md) · [Guía](guia.md) · [Configuración](configuracion.md)

**Puedes escuchar un texto sin conexión si ya instalaste la voz.** El lector pasa el texto al motor de voz de tu equipo. Si compruebas qué programas usan Internet, también puedes ver actividad de Yomika-Voice por las actualizaciones, que vienen activadas.

## Qué ocurre con tus datos

| Función | Qué sucede |
|---|---|
| Lectura y traducción local | Los motores instalados procesan el contenido en el equipo. Hy-MT2 se comunica con un servidor local en `127.0.0.1`. Esa dirección apunta a tu propia computadora. |
| Instalación, reparación y modelos opcionales | Se solicitan los componentes elegidos a sus proveedores, entre ellos GitHub, Hugging Face y el almacenamiento de modelos de Mozilla en Google Cloud. El proveedor puede ver la dirección IP de conexión y el archivo solicitado. |
| Actualizaciones | Yomika-Voice pide a GitHub la versión más reciente del repositorio. La consulta identifica la aplicación como `ReadAloud`. No incluye el texto de lectura, el audio ni el registro de uso. Si se actualiza, se descargan archivos adicionales. |
| Diagnóstico | «Copiar diagnóstico» coloca un resumen en el portapapeles. Revísalo antes de pegarlo en una incidencia pública, en especial si contiene rutas o fragmentos del registro. |

## Cómo controlar las conexiones y los registros

En **Ajustes > Acerca de**, desactiva **Actualizar solo**. Aparecerá **Avisarme cuando haya una versión nueva**. Desactívalo también para detener las consultas automáticas. Si dejas el aviso activo, se seguirá consultando GitHub una vez al día. «Buscar actualizaciones» mantiene la consulta manual.

El registro local de eventos está activado de fábrica. Guarda tiempos, motores, controles y características de las frases en `read_aloud_piper/runtime/eventos_AAAA-MM.jsonl`. La configuración inicial conserva 12 meses. El texto de las frases está desactivado por defecto. Si habilitas `EventLogText`, el registro puede contener lo que lees. Para dejar de generar estos eventos, configura `EventLog = $false`. Desactivarlo no elimina archivos anteriores.

Hay otro registro local independiente. Para decidir cuándo sugerir que apoyes el proyecto en GitHub, el lector guarda en `runtime/apoyo.json` un contador de usos y hasta diez fechas de uso distintas. Deja de contar cuando ya mostró la sugerencia. Si abres el enlace, tu navegador se conecta a GitHub.

## Alcance de la revisión

ONNX Runtime, que usa la voz de Qwen3-TTS, incluye en algunas compilaciones oficiales una telemetría hacia Microsoft que viene encendida. Yomika-Voice la apaga (`ORT_DISABLE_TELEMETRY`) antes de cargarlo. En la compilación de Linux lo comprobamos dentro de un contenedor sin red. En la de Windows revisada no encontramos ese envío.

En las rutas revisadas del lector no encontramos un envío automático de esas métricas a los desarrolladores. Las bibliotecas y los motores de terceros pueden cambiar entre versiones. Esta descripción no certifica que todos los ejecutables funcionen aislados de Internet. La preparación de voces y el entrenamiento tienen dependencias propias y requieren una revisión separada.
