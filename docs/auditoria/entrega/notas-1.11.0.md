# Borrador de las notas de la 1.11.0

Sin publicar. Al publicarla, el texto en inglés va en el release; el español es
para revisarlo. Describe la rc.11. Los perfiles del equipo y la muestra corta
**no** van en ella: son de la versión siguiente.

## English

**Read Aloud 1.11.0** plays a whole reading as one continuous stream and fixes
how numbers, ranges and currency are read.

### Highlights

- Continuous audio is on by default. There is no handover between sentence files, and if the audio device fails the reading continues from the same sentence with the file player.
- Ranges such as "5–8 km", "$20–$30" and "10–15%" keep both ends, and "10 000" is read as one number, with every engine.
- Audio that was cut short or saved incomplete is no longer reused.
- Stopping a translation while the GPU changes hands cancels it and gives the GPU back. If the translation model crashes, your custom voice returns after the current reading.
- Setup checks Visual C++ first, and a silent installation reports what is missing through its exit code.
- Buttons, sliders and the text panel have names for screen readers.

### Known limitations

- If continuous audio fails in the middle of a sentence, that sentence can have a gap of up to about one second and repeat up to about one second. If it fails while paused, playback may resume on its own. No text is lost.
- The voice identity check only works after calibrating your custom voice.
- The custom voice needs an NVIDIA card with at least 7 GB. GPU timings were measured on a single computer and will differ on yours.
- The clean Windows installation was tested with rc.10; rc.11 was tested as an upgrade on one computer.
- The installer is not code-signed, so Windows may show a warning.

### Going back to 1.10.3

1. Turn off automatic updates in Settings, About, or 1.11.0 will be installed again.
2. Quit Read Aloud from the tray icon and uninstall it, keeping your data when asked.
3. Install `ReadAloud-Setup-1.10.3.exe` from the 1.10.3 release.

Settings files from 1.11.0 load in 1.10.3, which ignores the options it does not know. Saved audio may be generated again.

## Español

**Read Aloud 1.11.0** reproduce cada lectura como una sola señal continua y
corrige cómo se leen las cifras, los rangos y las monedas.

### Lo principal

- El audio continuo viene activado. No hay cambio de archivo entre frases y, si el dispositivo falla, la lectura sigue en la misma frase con el reproductor de archivos.
- Los rangos como «5–8 km», «$20–$30» y «10–15 %» conservan sus dos extremos, y «10 000» se lee como un solo número, con todos los motores.
- El audio cortado o guardado a medias ya no se reutiliza.
- Detener una traducción mientras la tarjeta cambia de manos la cancela y devuelve la tarjeta. Si el traductor se cae, tu voz vuelve al terminar la lectura en curso.
- La instalación comprueba primero Visual C++, y la silenciosa dice con su código de salida qué faltó.
- Los botones, los controles deslizantes y el panel de texto tienen nombre para los lectores de pantalla.

### Limitaciones conocidas

- Si el audio continuo falla en mitad de una frase, esa frase puede tener un hueco de hasta un segundo, más o menos, y repetir otro tanto. Si falla en pausa, puede reanudarse sola. No se pierde texto.
- La comprobación de identidad de la voz solo funciona después de calibrar tu voz.
- La voz propia necesita una tarjeta NVIDIA de al menos 7 GB. Los tiempos con tarjeta se midieron en un solo equipo y en el tuyo serán otros.
- La instalación en un Windows limpio se probó con la rc.10; la rc.11 se probó como actualización en un equipo.
- El instalador no lleva firma digital, así que Windows puede mostrar un aviso.

### Volver a la 1.10.3

1. Apaga la actualización automática en Ajustes, Acerca de. Si no, se volverá a instalar la 1.11.0.
2. Sal de Read Aloud desde la bandeja y desinstálalo, conservando tus datos cuando lo pregunte.
3. Instala `ReadAloud-Setup-1.10.3.exe` desde el release de la 1.10.3.

La 1.10.3 abre los ajustes de la 1.11.0 y pasa por alto las opciones que no conoce. Es posible que el audio guardado se genere otra vez.

## Estable y candidata

| | 1.10.3 (estable) | 1.11.0-rc.11 (candidata) |
|---|---|---|
| Reproducción | Un archivo por frase | Una señal continua, con el de archivos de respaldo |
| Rangos y cifras | Podía faltar un extremo | Los dos extremos, con todos los motores |
| Audio guardado a medias | Podía reutilizarse | Se genera de nuevo |
| Parar una traducción mientras carga | El modelo se cargaba igual | Se cancela y suelta la tarjeta |
| Instalación silenciosa incompleta | Podía decir que terminó bien | Código de salida distinto de cero |
| Lectores de pantalla | Controles sin nombre | Todos con nombre; falta la prueba con Narrador |
| Copia de evaluación | — | Solo Piper y Bergamot, sin atajos globales ni actualizaciones. No representa la voz propia |
| Perfiles y muestra corta | No | No: van en la versión siguiente |
