# Candidata integrada 1.11.0-rc.12: instalar, volver atrás y probar

Solo local. No sustituye la versión habitual ni la rc.11: cada una tiene su
carpeta, su tubería y su mutex. Ninguna de las dos formas activa atajos globales
ni busca actualizaciones.

| | Copia portátil | Instalador de prueba |
|---|---|---|
| Para qué | Escuchar y usar la interfaz | Probar instalación, actualización y vuelta atrás |
| Voces | Piper en español e inglés | Las que baje al instalar |
| Se quita | Borrando su carpeta | Desde Aplicaciones de Windows, «RA prueba» |

## Copia portátil

1. Comprueba las sumas desde la carpeta de la copia: `sha256sum -c SHA256SUMS.txt` en Git Bash. Todas deben decir OK antes del primer uso.
2. Copia un texto y abre `Leer portapapeles.vbs`.
3. Para volver a la versión habitual, abre `cerrar_read_aloud.vbs` y úsala como siempre. No hay nada que deshacer.

## Actualizar y volver atrás con el instalador

1. Guarda una copia de `read_aloud_piper\runtime\ajustes.json` y de `config\terms_*.tsv` si los cambiaste.
2. Instala la candidata sobre la anterior. Conserva voces, ajustes y diccionario.
3. Para volver, desinstala conservando tus datos e instala la versión anterior. Abre los ajustes de la nueva y pasa por alto lo que no conoce.
4. Antes de volver a la 1.10.3 de verdad, apaga la actualización automática.

## Prueba de diez minutos

| Qué haces | Qué debe pasar |
|---|---|
| Lee un documento largo, de más de 50 páginas | Suena en uno o dos segundos |
| Pulsa avanzar cinco veces seguidas | Avanza cinco veces, aunque aún no haya audio |
| Pausa un minuto y continúa | Sigue donde calló, sin espera |
| Salta cerca del final y vuelve atrás | Suena en un segundo y sigue el orden del texto |
| Abre Ajustes con la tuerca, vuelve a pulsarla, ábrelos y haz clic fuera | Se abren, se cierran y se vuelven a cerrar |
| Cambia «Generación anticipada» durante una lectura | La lectura no se corta ni cambia de voz |
| Prueba los cuatro perfiles y vuelve a Automático | Máximo pide confirmación; tus ajustes vuelven |
| Pulsa Detener durante una lectura larga | Se cierra enseguida |
| Compara números, tablas y nombres con el original | No falta nada |

Aparte queda la [prueba con Narrador](narrador.md). Añade una fila: con Narrador
encendido, elige otro perfil. Debe decir también la nota que cambia debajo.
