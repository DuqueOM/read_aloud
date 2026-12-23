---
name: publicar-version
description: Fusiona la rama de una versión de Yomika-Voice en main y la publica en GitHub (PR, CI, CHANGELOG, etiqueta, release e instalador). Úsala cuando el usuario diga que una versión está lista, pida fusionarla o publicarla, o pregunte qué falta para hacerlo.
---

# Publicar una versión

Requiere que el usuario autorice, en ese momento y para esa versión, fusionar y publicar.
Sin ese sí, haz solo «Antes» y di qué falta.

En lo que sigue, `X.Y.Z` es la versión y `vX.Y.Z` la rama. La etiqueta se llama igual que la
rama: usa siempre `refs/heads/vX.Y.Z` y `refs/tags/vX.Y.Z`.

## Antes

1. La rama está limpia, subida y contiene `origin/main`.
2. `VERSION` dice `X.Y.Z`, sin `-dev` ni `-rc`, y es mayor que la última publicada. Si no
   coincide con la etiqueta, el flujo Release falla y no hay instalador.
3. `CHANGELOG.md` tiene la entrada de `X.Y.Z`, en inglés y con todo lo que nota quien usa la
   app. La fecha se pone el día en que se publica.
4. README y guías, en los dos idiomas, describen lo que cambió.
5. Pasan las pruebas (skill `probar-lector`).
6. `tools/check_terms.ps1 -Historial` no encuentra nada. Si avisa de que falta la lista, no
   revisó nada: búscala antes de seguir.

## Fusionar y publicar

1. Abre el PR de la rama a `main` y espera a que la CI termine en verde en las dos ediciones.
2. Fusiona con merge commit, nunca con squash.
3. Crea la etiqueta anotada sobre el commit de `main` que tiene la versión y el CHANGELOG
   finales, y sube solo `refs/tags/vX.Y.Z`. Una etiqueta publicada no se mueve: si algo salió
   mal, el arreglo es una versión nueva.
4. `gh release create vX.Y.Z --verify-tag --latest` con notas en inglés: lo destacado, las
   limitaciones conocidas y cómo volver a la versión anterior si cambia algo de los datos.

## Comprobar

- El flujo Release terminó bien y el release tiene los dos instaladores,
  `Yomika-Voice-Setup-X.Y.Z.exe` y `ReadAloud-Setup-X.Y.Z.exe` (el que buscan la 1.11.0 y
  anteriores para actualizarse), cada uno con su `.sha256`.
- La suma de cada instalador descargado coincide con la publicada.
- `main`, la etiqueta y el release apuntan al mismo commit.

Si el lector de diario del usuario corre desde otra carpeta de prueba, recuérdale que hay que
devolver los accesos a la instalación normal. No lo hagas sin avisar: cierra su lector.
