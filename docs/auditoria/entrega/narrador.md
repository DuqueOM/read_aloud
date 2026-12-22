# Probar la candidata con Narrador, en cinco minutos

Solo hace falta el teclado. Narrador se enciende y se apaga con
**Ctrl+Windows+Enter**. Se usa la copia de evaluación, con la voz básica: los
atajos globales siguen siendo de la versión habitual, así que la lectura se pide
con `Leer portapapeles.vbs`.

Marca cada fila con sí o no. Si algo falla, anota lo que dijo Narrador y en qué
control estabas.

| Minuto | Qué haces | Qué debe pasar |
|---|---|---|
| 0 | Copia un texto de dos o tres párrafos y enciende Narrador | Narrador anuncia que está activo |
| 0:30 | Abre `Leer portapapeles.vbs` | Aparece el reproductor y empieza la lectura. Las dos voces se oyen a la vez: es normal |
| 1 | Pasa al reproductor con Alt+Tab o con un clic y pulsa Tab varias veces | Dice el nombre de cada botón: retroceder, pausar o continuar, avanzar, velocidad, volumen, ajustes. Ninguno se oye solo como «botón» |
| 1:30 | En «Pausar o continuar», pulsa Espacio dos veces | La lectura se detiene y después sigue desde el mismo punto |
| 1:45 | En «Volumen», pulsa Espacio, flecha abajo dos veces y Esc | Dice «Volumen» y su valor al cambiar. Al cerrar, vuelve al botón. **La rc.12 no lo tiene:** ahí el volumen no se podía cambiar con el teclado |
| 2 | Sigue con Tab hasta la barra de posición y pulsa flecha derecha | Dice «Posición de la lectura» con su valor, y el audio avanza |
| 2:30 | Ve a «Mostrar el texto que se está leyendo» y pulsa Espacio. Pulsa Tab hasta el texto | El botón cambia de nombre al abrir el panel. El panel se anuncia como «Texto de la lectura» y se puede recorrer con las flechas |
| 3 | Ve a «Ajustes» y pulsa Espacio | Se abre la ventana de ajustes y dice su título |
| 3:30 | En «Buscar un ajuste», escribe `pausa` y pulsa Tab | Cada resultado dice su nombre y su valor |
| 4 | Entra en «Apariencia» y recorre dos listas y un control deslizante | Dice nombre, valor y, donde la hay, la explicación |
| 4:30 | Pulsa Esc y después cierra con `cerrar_read_aloud.vbs` | Los ajustes se cierran y la candidata termina |
| 5 | Apaga Narrador con Ctrl+Windows+Enter | |

**Se aprueba** si se puede leer, pausar, mover y cambiar un ajuste sin mirar la
pantalla y ningún control queda sin nombre. **No se aprueba** si el foco se
pierde o queda atrapado, o si un botón necesario no dice qué hace.

Las pruebas automáticas ya comprueban que cada control tiene nombre. No
comprueban cómo suena ni si el orden tiene sentido: para eso es esta prueba.
