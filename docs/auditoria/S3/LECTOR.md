# Audio continuo en el lector completo

21 de diciembre de 2026. Copia portátil de 1.11.0-rc.5 con ventana WPF, voz Piper y dispositivo real de Windows. La señal es la que Windows recibe del proceso, sin micrófono. No es una escucha humana.

| Caso | Resultado |
|---|---|
| Lectura seguida, 6 frases, 1x | Todas completas (parecido 0,995 a 1,000), 5 uniones a 0,0 ms |
| Igual con 1.11.0-rc.4 (WPF y `PcmPreload`) | Todas completas; dos uniones montan 64 y 69 ms del silencio final |
| Lectura seguida a 0,9x | 31,877 s frente a 31,888 s esperados; WPF, 32,018 frente a 32,005 |
| Pausa de 62 s a 1x | Silencio de 61,99 s; sigue 9,5 ms antes de donde calló |
| Pausa de 62 s a 0,9x | Termina la lectura; mismo punto en el reloj (3,13 y 3,16 s); 0 reaperturas |
| Pausa de 62 s en una traducción | Silencio de 62,02 s; sigue 1,5 ms después; frases siguientes unidas a 0,0 ms |
| 6 saltos de frase y de tiempo, 4 cambios de velocidad, 10 pausas y 10 reanudaciones seguidas | Terminan; sin errores ni reaperturas |
| 46 inicios de lectura | 45 completos. Uno perdió 70 ms con voz al empezar |

El inicio incompleto fue la primera lectura de una sesión, durante una traducción y con tres lectores a la vez. No se repitió en seis intentos iguales. No se sabe si lo perdió el dispositivo o la captura.

Red: 26 procesos vigilados durante las tres pausas, ninguna conexión externa.

Falta comprobar: cambiar o desconectar el dispositivo durante una lectura (solo simulado, con vuelta al reproductor de archivos), y la escucha humana.

Herramientas: `lector-fisico.ps1` (lanza la copia y le manda órdenes; suena), `Captura` (señal), `lector-analiza.py` (frases y uniones) y `lector-corte.py` (punto de la pausa). `lector-fisico.ps1` exige una copia con su propia tubería.
