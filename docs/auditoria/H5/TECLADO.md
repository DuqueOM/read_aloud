# Teclado, foco, avisos y tamaño del texto

22 de diciembre de 2026. `teclado-aislado.ps1` carga las ventanas de verdad en
otro escritorio de Windows, que no se ve ni recibe el ratón o el teclado de
nadie. No hay lector, voz, audio, tubería ni atajos. Va también en la suite.

**Todo es simulado.** Las teclas entran por WPF, no por el teclado. La escala de
Windows se imita. Nadie escuchó Narrador ni miró la pantalla.

| Qué se comprueba | Dónde |
|---|---|
| Tab llega a todos los controles y vuelve al principio | Reproductor en tres anchos y todas las páginas de Ajustes |
| Lo que recibe el foco tiene nombre, queda a la vista y se distingue | Igual. Distinguirse es que al menos 40 puntos cambien de brillo con claridad |
| Velocidad, volumen y menú «…»: abrir, recorrer, elegir, Escape y vuelta del foco | Reproductor |
| Un aviso se dice una vez cada vez que aparece, y nada mientras no cambia | Aviso de poca memoria: 35 pulsos, 2 apariciones, 2 avisos |
| Un ajuste cambiado con el teclado queda en el disco | Un interruptor y una lista |
| Ningún texto cortado | Al 100 % en español, al 125 % en español y al 150 % en inglés, con Ajustes en una pantalla de 1366×768 |

Resultado: 118 comprobaciones al 100 % y 119 en las otras dos escalas, sin
fallos. El medidor de recortes detecta un texto cortado a propósito.

## Lo que se corrigió

- **El volumen no se podía cambiar con el teclado, ni usar el menú «…».** Se abrían con Espacio, pero el foco no entraba. En las velocidades pasaba igual.
- **No se veía el foco** en los deslizadores, en la barra de posición ni en la lista de pronunciación: Windows lo marca en negro sobre el fondo oscuro.
- **Los avisos largos se cortaban** con puntos suspensivos en un reproductor angosto. Ahora pasan a dos líneas.

## Lo que falta, con una persona

- La [prueba con Narrador](../entrega/narrador.md).
- Windows al 125 y 150 % de verdad, y con dos monitores de escala distinta: aquí solo se imita el tamaño, no cómo Windows mueve la ventana.
- La ventana del diccionario con el teclado: no se comprobó. Se abre con Ctrl+clic o con el menú del texto.
