# Si algo falla

[English](troubleshooting.md) · [Guía de uso](guia.md)

Antes que nada:

```powershell
.\read_aloud.ps1 -Diagnose
```

Eso revisa el motor, las voces, el diccionario, los ajustes y si el proceso
residente está vivo. El registro está en
`read_aloud_piper\runtime\daemon.log`.

## Instalé Yomika-Voice y no tiene voz (falta el motor o las voces)

Si la descarga que hace el instalador falló (sin internet, un firewall, un
antivirus, un proxy), Yomika-Voice lo avisa al abrirse y ofrece descargar el
motor y las voces. También sirve "Instalar o reparar las voces" del menú
Inicio, que abre una ventana con el avance y se puede repetir sin riesgo: lo
que ya está no se vuelve a bajar.

Si `setup.log` dice "Acceso denegado" al reemplazar `espeak-ng.dll` (u otro
archivo de `bin\piper`), es que un `piper.exe` seguía abierto y Windows no deja
sobrescribir sus DLL. Desde la 1.3.2 el instalador y `setup.ps1` lo cierran antes
y el motor se reemplaza de una vez; en la 1.3.1 o anterior, cierra Yomika-Voice
(bandeja > Salir) y ejecuta `parar_read_aloud.ps1` (o, en PowerShell:
`Get-Process piper | Stop-Process -Force`) y vuelve a abrir "Instalar o
reparar las voces".

Si sigue fallando, mira `read_aloud_piper\runtime\setup.log`: dice qué archivo
no se pudo bajar y por qué. Hace falta acceso a `github.com` (el motor, los
traductores y el diccionario), `huggingface.co` (las voces y los modelos de
lenguaje), `storage.googleapis.com` (la traducción básica de cada idioma) y
`en-word.net` (las definiciones). Si Piper no arranca aunque esté descargado, suele faltar el
Visual C++ Redistributable de Microsoft: `setup.ps1` lo detecta y lo instala
(Windows pide permiso de administrador una vez); a mano:
https://aka.ms/vs/17/release/vc_redist.x64.exe.

## La instalación dice que falló la prueba de la voz

Es el paso en que Yomika-Voice genera una frase con la voz recién instalada. La
1.5.5 y anteriores lo contaban como un fallo de descarga («La prueba de
funcionamiento no genero audio»); desde la 1.5.6 el aviso dice la voz y el
motivo. Causas conocidas:

- Una carpeta de instalación con tildes, eñes u otras letras fuera del inglés
  (por ejemplo, el nombre de usuario de Windows): corregido en la 1.5.6.
- Un motor de voz incompleto o dañado: desde la 1.5.6 se vuelve a instalar
  solo, una vez.
- Un antivirus que bloquea `piper.exe`: mira su historial de protección.
- Falta el Visual C++ Redistributable (el enlace está en la sección
  anterior).

Si no es ninguna, abre una incidencia con las líneas de `setup.log` que dicen
`Carpeta destino` y `la prueba no genero audio`. El archivo está en
`%LOCALAPPDATA%\Programs\Yomika-Voice\read_aloud_piper\runtime\setup.log`.

## Después de actualizar se ve como antes, o falta la traducción

1. Reinicia Yomika-Voice: menú del icono de la bandeja, «Reiniciar
   Yomika-Voice» (o Ajustes, Acerca de). Si el icono no tiene esa opción, es la
   versión anterior la que sigue abierta: «Salir de Yomika-Voice» y ábrelo
   desde el menú Inicio.
2. En Ajustes, Acerca de, mira la versión.
3. Si falta la traducción o el diccionario: Ajustes, Modelos y equipo,
   **Descargas y reparación**. Si algo instalado falla, ahí mismo, «Comprobar».
4. Si sigue igual, desinstala e instala de nuevo: al desinstalar puedes
   conservar tus ajustes y tus cambios de pronunciación.

Si te pasa, abre una incidencia con «Copiar diagnóstico» (Ajustes, Acerca
de): nos pasó una vez al actualizar desde la 1.3.5 y todavía buscamos por
qué.

## No suena nada al pulsar el atajo

**Comprueba que Yomika-Voice está corriendo.** Busca su icono (una Y con
ondas de sonido) en la bandeja del sistema, junto al reloj. Si no está, el
proceso residente no está activo: arráncalo como se explica abajo.

**Comprueba que el proceso residente está vivo.** El diagnóstico lo dice. Si
no lo está, arráncalo:

```powershell
powershell -File .\read_aloud_daemon.ps1
```

**Comprueba que el atajo no está ocupado.** Si otro programa ya tiene
`Ctrl+Alt+V`, Yomika-Voice lo avisa con un globo al arrancar y lo anota en
`daemon.log` ("no disponible: in-use"). Prueba a leer desde la consola con
`.\read_aloud.ps1`; si así suena, el problema es el atajo y no el lector.
Cámbialo en Ajustes, Atajos de teclado.

## Empieza a leer y se corta

Mira el registro. Lo más probable es que el proceso de Piper se haya caído; el
residente lo levanta solo en el siguiente fragmento, pero el que estaba en
curso se pierde.

Si pasa con un texto concreto, búscalo con `.\read_aloud.ps1 -ShowPlan`. Una
frase larguísima, sin puntos, se sintetiza en un solo fragmento, y partirla con
algún punto ayuda.

## A otra velocidad empieza unas palabras tarde

Hasta la 1.5.6, con una velocidad distinta de 1x (0,9x, 1,25x...), el
reproductor de Windows se saltaba a veces el principio de cada frase, entre
0,4 y 0,9 s: parecía que la lectura empezaba unas palabras tarde, y la palabra
resaltada también, aunque al volver atrás con la barra se oía completa. Ya no
pasa: a otra velocidad, cada frase arranca callada un instante, vuelve a su
principio y suena entera. Si tienes una versión anterior, actualiza o lee a 1x.

## Lee el inglés con acento español

**Falta la voz en inglés.** El diagnóstico lo marca en rojo. Instálala:

```powershell
.\setup.ps1
```

**El texto no se detectó como inglés.** Míralo con `.\read_aloud.ps1 -ShowPlan`.
Si son frases sueltas de menos de cinco palabras, se leen en el idioma de la
frase anterior a propósito; es lo que evita que la voz salte a cada momento.
Para ese texto, fuerza el idioma con `-Language English`.

## Un idioma que agregué no se lee, o se lee con otra voz

Son idiomas demo (francés, alemán, portugués e italiano): ningún hablante los
ha revisado. Míralo con `.\read_aloud.ps1 -ShowPlan`, que dice el idioma de
cada parte.

- **El italiano no se lee con Piper.** Solo con la voz de alta calidad, que
  pide una tarjeta NVIDIA de 8 GB: prepárala y elígela en Ajustes, Idiomas y
  voces. Por qué, en [idiomas.md](idiomas.md#más-idiomas-demo).
- **Las frases de menos de cinco palabras** siguen en el idioma de la frase
  anterior. Para forzarlo: `-Language fr` (o `de`, `pt`, `it`).
- **Falta la voz.** Ajustes, Idiomas y voces, lo dice junto al idioma. Se
  vuelve a bajar con `.\setup.ps1 -AddLanguage fr` o con «Instalar o reparar
  las voces» del menú Inicio.

## La voz de alta calidad sale apagada o no aparece

Es Qwen3-TTS: pide una tarjeta NVIDIA de 8 GB y tener Qwen3-TTS instalado, que
la app no baja sola (ver [voz-personalizada.md](voz-personalizada.md#1-instalar),
opción `-SoloLectura`, unos 9 GB). Con las dos cosas, el botón **Preparar la
voz de alta calidad** de cada idioma la deja lista en unos minutos. Debajo de
las voces, Ajustes dice qué falta. Mientras tanto se lee con Piper.

## Falta el diccionario, o no encuentra una palabra

**«El diccionario no está instalado».** El botón de esa ventana abre Ajustes,
Modelos y equipo, **Descargas y reparación**: ahí se baja (22 MB). En la
consola, `.\setup.ps1 -Component dictionary`.

**No encuentra la palabra.** En los idiomas demo, uno de cada cinco o seis
términos no está (más del español hacia ellos), y sus definiciones son las de
la palabra en inglés. El español y el inglés tienen las suyas.

## Lee el original en vez de la traducción

La traducción cambió una cifra, perdió una negación o dejó algo fuera, y por
eso no se leyó. Qué se comprueba y cómo cambiarlo, en
[traduccion.md](traduccion.md#cuando-una-traducción-es-dudosa).

## Un término técnico suena mal

Cámbialo en Ajustes, **Pronunciación**: busca la palabra, escribe cómo se dice,
pruébala y guárdala. Vale desde la lectura siguiente. La tabla de equivalencias
de sonidos está en [idiomas.md](idiomas.md#cómo-añadir-un-término).

## Suena dos veces

No debería pasar: una orden nueva reemplaza la anterior, y un texto idéntico
recibido en menos de un segundo y medio se ignora.

Si ocurre, hay dos procesos residentes. Ciérralos todos; la próxima lectura
arranca uno solo:

```powershell
. .\lib\ReadAloud.Core.ps1
Send-ReadAloudCommand -PipeName 'read_aloud_pipe' -Command @{ cmd = 'quit' }
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*-File*read_aloud_daemon.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId }
```

## La ventana del reproductor estorba

Arrástrala a donde quieras; recuerda la posición. Para quitarla del todo, pon
`ShowPlayer = $false` en los ajustes: los atajos de pausa y salto siguen
funcionando sin ella.

## PowerShell no deja ejecutar los scripts

Es la política de ejecución de Windows. Llámalos así:

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
```

O permite los scripts de tu usuario de forma permanente:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

## setup.ps1 no descarga nada

Suele ser un proxy corporativo o el antivirus bloqueando la conexión. Las
descargas del motor y de las voces salen de `github.com` y de
`huggingface.co`.

Puedes bajar los archivos a mano y dejarlos en su sitio:

- Motor: `piper_windows_amd64.zip` de las
  [versiones de Piper](https://github.com/rhasspy/piper/releases), descomprimido
  en `read_aloud_piper\bin` de modo que quede `read_aloud_piper\bin\piper\piper.exe`.
- Voces: el `.onnx` y su `.onnx.json` de
  [piper-voices](https://huggingface.co/rhasspy/piper-voices), en
  `read_aloud_piper\voices`.

## Ocupa mucho disco

Los WAV temporales se borran al terminar cada lectura, y los que sobrevivan a
un corte se limpian cuando arranca el proceso residente. Para vaciarlos ahora:

```powershell
.\read_aloud.ps1 -Stop
Remove-Item .\read_aloud_piper\tmp\*.wav -Force
```

El diagnóstico te dice cuánto ocupan.

Lo que más pesa son los modelos. Todo está en `read_aloud_piper`: el motor y
las voces (de 60 a 115 MB cada una), la traducción básica (112 MB), la alta
(1,17 GB) y el modelo grande para la tarjeta (4,6 GB), y el diccionario (unos
50 MB). Un idioma se quita en Ajustes, Idiomas y voces, **Quitar**, y se lleva
sus voces. Un modelo de traducción que no uses se borra de
`read_aloud_piper\traduccion\modelos` con Yomika-Voice cerrado.

## Quitar el arranque automático

```powershell
.\install_startup.ps1 -Uninstall
```

Eso borra los accesos directos de la carpeta de Inicio y cierra el proceso
residente. Los archivos del repositorio no se tocan.
