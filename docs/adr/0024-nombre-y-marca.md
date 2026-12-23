# 0024. La app se llama Yomika-Voice

Estado: aceptada (23 de diciembre de 2026). Versión 1.12.0.

## Contexto

«Read Aloud» describe la función, y hay varias apps con casi el mismo nombre. La app pasa a
llamarse **Yomika-Voice, by DuqueOM**, y el taller de voces, **Yomika-Studio**. *Yomi* es
«lectura» en japonés.

## Decisión

Cambia lo que se ve: ventanas, avisos, accesos directos, instalador, guías, repositorio e iconos.

No cambia lo que usan los programas, porque renombrarlo rompería instalaciones sin que nadie lo
note:

- el `AppId` del instalador, con el que una versión anterior se actualiza en su carpeta;
- `read_aloud_piper`, los archivos `read_aloud*.ps1` y `lib/ReadAloud.*.ps1`;
- la tubería, el mutex y los nombres de los ajustes;
- `%LOCALAPPDATA%\Read Aloud\cuda0.lock`, la reserva de la tarjeta que comparte con el taller.

Las versiones publicadas, el historial y los ADR anteriores conservan el nombre con que se
escribieron.

## Actualizar desde la 1.11 o anterior

- Esas versiones solo aceptan un instalador llamado `ReadAloud-Setup-<versión>.exe`. Cada release
  lleva el mismo archivo con los dos nombres, cada uno con su `.sha256`.
- Consultan `DuqueOM/read_aloud`. GitHub redirige ese nombre mientras no exista otro repositorio
  que lo use: no hay que volver a crearlo.
- El instalador quita los accesos directos anteriores para que no queden los dos.

## Iconos

`iconos/yomika-voice.svg` es el logo. Hasta 32 px, el `.ico` usa `yomika-voice-mini.svg`: el mismo
dibujo con trazos más gruesos y sin borde, porque a 16 px el original se emborrona.
`read_aloud_piper/read_aloud.ico` es una copia, para los accesos creados antes de la 1.12 en una
copia de git.

El acento de fábrica es `yomika`: fondos azul marino, cian en textos y controles, violeta tenue en lo elegido y rosa en la palabra que se lee. Es el único acento que cambia también los fondos; los demás quedan como estaban. Yomika-Studio usa los mismos colores ya mezclados sobre su fondo.
