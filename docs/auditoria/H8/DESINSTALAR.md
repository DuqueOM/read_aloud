# Datos personales al desinstalar

22 de diciembre de 2026. Revisión estática y pruebas puras. **Ningún instalador
ni desinstalador se ejecutó con este código**: falta la validación física.

## Qué hacía mal

| Situación | Antes | Ahora |
|---|---|---|
| Desinstalar en silencio | Borraba ajustes, historial y diccionario | Los conserva |
| `settings.psd1` instalado por una versión anterior | El registro antiguo de Inno Setup lo borra aunque la regla nueva diga que no | Se copia antes y se devuelve después |
| Cancelar el asistente de desinstalar | La primera corrección dejaba una copia por cada intento: `InitializeUninstall` corre antes de preguntar | La copia se hace ya confirmado (`usUninstall`), y antes de borrar nada |
| La copia no se puede escribir o leer | Se cancelaba sin decir nada | Se cancela y se dice por qué |
| Falla algo al borrar | Los ajustes se devolvían al final | Se devuelven lo primero |
| Actualizar dos veces | La copia de `terms_*.tsv` escribía encima de la anterior: lo editado a mano se perdía a la segunda | Copias numeradas; una igual no se repite |
| Voz, modelo o diccionario agregado a mano | Se borraba con la carpeta, aunque la documentación invita a ponerlo ahí | Se queda |
| Kokoro, si se conservan los datos | Quedaba en el disco (354 MB) | Se quita |
| `read_aloud_piper` enlazada a otro disco | `DelTree` no entra en un enlace, pero sí pasa por uno que esté más arriba | No se borra nada detrás de un enlace |

## Cómo se distingue lo descargado

`quitar_descargas.ps1` corre al desinstalar, mientras aún están los catálogos de
`config`. Un archivo se borra si está en el catálogo y su tamaño y su SHA-256
coinciden. Las excepciones:

- Lo que sale de un `.gz` se compara con `sumas.txt`. Las instalaciones anteriores a ese registro no tienen suma: se borra por su nombre, que solo pone `setup.ps1`.
- Un modelo de más de 500 MB se da por suyo con el nombre y el tamaño exactos.
- `llama` y cada diccionario del catálogo se borran enteros, porque `setup.ps1` también los reemplaza enteros.
- Si PowerShell no puede correr, las descargas se quedan. Nunca al revés.

Con un No explícito se borra todo, también lo agregado a mano. La pregunta lo dice.

## Qué desinstalador corre

Leído en el código de Inno Setup 6.7.3 (`Setup.Uninstall.pas`,
`ExtractLatestRecData`): cada instalación añade su código al registro y corre **el
más reciente que se compiló con la misma versión de Inno Setup que
`unins000.exe`**.

- Después de volver a la rc.11 o a la 1.10.3 corre el código antiguo, que borra los datos en silencio. No se puede corregir desde la versión nueva: hay que avisarlo.
- El CI usa la versión de Inno Setup que traiga la máquina. Si una versión nueva se compilara con un Inno Setup más antiguo que el de la instalada, seguiría corriendo el código anterior. Conviene mirar la versión en el registro del CI antes de publicar.

## El bloqueo por telemetría

La revisión automática detuvo `conservar_datos.py` por tráfico a
`dc.services.visualstudio.com`. No se repitió. Buscando ese destino en los
archivos instalados, sin ejecutar nada:

| Programa | Archivos | Contienen ese destino |
|---|---|---|
| PowerShell 7 | 312 | `Microsoft.ApplicationInsights.dll` |
| Inno Setup 6.7.3 | 52 | Ninguno |
| Windows PowerShell 5.1 | 3 | Ninguno |
| Python | 50 | Ninguno |

El ensayo solo llama a Python e Inno Setup. Lo más probable es que la conexión
fuera la telemetría propia de PowerShell 7, si la consola que lo lanzó era
`pwsh`: se apaga con `POWERSHELL_TELEMETRY_OPTOUT=1` antes de abrirla. Es un
indicio, no una prueba. El lector instalado usa la 5.1.

## Qué falta comprobar en un equipo

Con autorización, y mejor en un Windows limpio:

1. Actualizar desde la 1.10.3, desinstalar en silencio y ver que siguen los datos.
2. Cancelar la desinstalación y ver que no queda ninguna copia nueva.
3. Desinstalar con `settings.psd1` abierto en exclusiva: debe decirlo y no borrar nada.
4. Responder No y ver que se borra todo.
5. Volver a la versión anterior y desinstalar: borra los datos, como se avisa.
