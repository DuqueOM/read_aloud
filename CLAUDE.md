# Yomika-Voice: notas para Claude

Lo que no se deduce leyendo el repo. Cómo funciona por dentro: `docs/como-funciona.md`;
decisiones de diseño: `docs/adr/`; fallos conocidos: `docs/problemas.md`;
pruebas: `tests/README.md`. Skills del repo: `probar-lector` y `publicar-version`.

El motor para crear voces es otro proyecto, con su propio repositorio. Aquí solo se lee con
ellas: `voz_personalizada/` es el proceso anterior.

## Versiones, ramas y releases

- Cada versión va en su rama `vX.Y.Z`, sacada de `main`, con un PR. El número vive en `VERSION`.
- Las correcciones van a la rama de la versión en curso y se suben a ella cuando pasan las
  pruebas. No abrir otra rama en el remoto para un arreglo de esa versión.
- No fusionar, etiquetar ni publicar sin que el usuario lo autorice en ese momento.
- La entrada de `CHANGELOG.md` (en inglés, Keep a Changelog) va en la rama de la versión, antes de fusionar.
- Al fusionar (merge commit), con la skill `publicar-version`, en el mismo paso: `git tag -a vX.Y.Z`,
  push de la etiqueta y `gh release create --latest` con notas. Las etiquetas publicadas no se mueven.
- Commits, ADR e informes internos en español. La documentación pública (README y guías) va en
  inglés con su versión en español; `CHANGELOG.md` y las notas del release, en inglés.

## Nunca

- Subir binarios ni modelos: Piper, voces `.onnx`, traductores y diccionario los
  instala `setup.ps1` (ver `.gitignore`). Los datos y modelos de una voz
  personalizada tampoco van al repo.
- Poner en archivos, commits o nombres de rama rutas locales, datos de un equipo
  concreto o el origen de una voz de prueba: el repo es público.
  `tools/check_terms.ps1` (en pre-commit) los busca con una lista que no se versiona.

## Trampas

- El código tiene que correr en Windows PowerShell 5.1 y en PowerShell 7 (la CI prueba
  las dos). El lector instalado arranca con `powershell.exe`, que es la 5.1: nada de
  sintaxis solo de la 7 (`??`, `?.`, ternario, `-Parallel`).
- El usuario usa Yomika-Voice a diario en este equipo. Hay una sola tubería
  (`read_aloud_pipe`, en `lib/ReadAloud.Core.ps1`), un solo mutex
  (`Global\read_aloud_daemon_v2`, en `read_aloud_daemon.ps1`) y los mismos atajos:
  un daemon de prueba le quita el lector, recibe sus atajos y lecturas, y arrancarlo
  borra WAV de `read_aloud_piper\tmp`. Avisar antes, y probar en una copia aislada
  con otro nombre de tubería y de mutex.
- Para probar la síntesis sin que suene nada, mandar `speak` y enseguida `stop` por la
  tubería. La orden `translate` solo deja la traducción en `daemon.log`; la que lee es
  `translate-read`.
- Un error que impide usar la app se corrige enseguida, cada uno en su commit y con su
  prueba de regresión, aunque la tarea en curso sea otra. Al reportar errores,
  clasificar su gravedad sin inflarla.
