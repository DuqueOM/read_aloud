# Candidata 1.11.0-rc.14: probar en diez minutos

Solo local y sin publicar. Tiene su carpeta, su tubería y su mutex: no toca la
versión habitual ni las candidatas anteriores, no activa atajos globales y no
busca actualizaciones. Lee con las voces básicas de español e inglés.

1. En la carpeta de la copia, `sha256sum -c SHA256SUMS.txt` en Git Bash debe decir OK en todas las líneas.
2. Copia un texto y abre `Leer portapapeles.vbs`.
3. Para terminar, abre `cerrar_read_aloud.vbs`. Para quitarla, borra su carpeta.

| Prioridad | Qué haces | Qué debe pasar |
|---|---|---|
| 1 | Pausa un minuto y continúa | Sigue donde calló, con la misma voz |
| 1 | Cambia de altavoces a audífonos durante una lectura | Sigue en la misma frase |
| 1 | Lee un documento de más de 50 páginas | Suena en uno o dos segundos |
| 2 | Pulsa avanzar cinco veces seguidas y luego vuelve atrás | Avanza cinco veces y respeta el orden del texto |
| 2 | Volumen y menú «...» solo con el teclado: Espacio, flechas, Esc | Cambian, se cierran y el foco vuelve a su botón |
| 2 | Compara cifras, tablas y nombres con el original | No falta nada |
| 3 | Cambia el perfil y la generación anticipada durante una lectura | No se corta |

La [prueba con Narrador](narrador.md) va aparte y toma cinco minutos.

## Qué cambia respecto de la rc.13

- Agregar o crear una voz de Qwen comprueba antes la memoria libre y gasta menos. Tampoco se puede ver en esta copia.

## Qué cambia respecto de la rc.12

- Una lectura que ya sonó con la voz propia la espera si falla, falta memoria o la tarjeta está ocupada. Un botón permite seguir con la básica desde la misma frase. Esta copia no trae la voz propia, así que aquí no se puede ver.
- Si Windows no deja leer la memoria libre, la voz propia no se carga.
- Al importar una voz exportada como paquete se comprueban su versión y sus sumas.
- El desinstalador conserva los datos salvo que se responda que se borren. En modo silencioso también los conserva.
- Menús del reproductor con teclado, foco visible y avisos que no se cortan.
- Si el audio continuo falla a mitad de una frase, sigue en el punto exacto.

## Qué no demuestra

La voz propia, el desinstalador en un Windows limpio, Narrador y la escala real
de pantalla al 125 y 150 % se deciden aparte. Que esta copia funcione no los aprueba.
