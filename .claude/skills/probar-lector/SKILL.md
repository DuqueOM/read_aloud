---
name: probar-lector
description: Prueba un cambio de Yomika-Voice con la suite de Pester en Windows PowerShell 5.1 y PowerShell 7 y, si hace falta, con el lector de verdad en una copia aislada, sin tocar el que el usuario tiene abierto. Úsala antes de cada commit de código, al corregir un error o cuando pidan comprobar que algo funciona.
---

# Probar un cambio

## Con cada corrección

1. Escribe primero la prueba de regresión y comprueba que falla sin el arreglo.
2. Corre las pruebas del archivo que tocaste, en las dos ediciones. `tests/README.md` dice qué
   prueba cada una.
3. Antes de subir, la suite completa en las dos:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_pester.ps1
   ```

   ```powershell
   pwsh -NoProfile -File tools\run_pester.ps1
   ```

   Pueden ir a la vez, y repartidas por archivos tardan menos. Informa de cuántas pasan,
   fallan y se omiten: una omitida no es una que pasa.
4. `tools\run_psscriptanalyzer.ps1` si cambió PowerShell. Lo de Python, con
   `python -m unittest discover -s tests` (pide `numpy`).

Si cambió la lectura a propósito, `tests\actualizar_planes.ps1` rehace los planes esperados:
revisa la diferencia línea por línea antes de aceptarla.

## Con el lector de verdad

Solo si el cambio toca audio, ventanas, atajos, la tubería o los motores.

- Usa una copia aislada (`tools\copia_aislada.ps1`): otra tubería, otro mutex, sin atajos y con
  datos propios. Nunca arranques la rama tal cual, porque le quita el lector al usuario.
- Lanza lo pesado con `tools\prueba_acotada.ps1`. El código 65 significa que no empezó y el 66
  que se cortó: ninguno de los dos cuenta como prueba pasada. No bajes los mínimos para que
  quepa.
- Usa textos inventados. No grabes la salida de audio del equipo.
- Cierra solo los procesos que abriste.

Lo que tiene que oír o ver una persona (cómo suena una voz, Narrador) se deja anotado como
pendiente. Una simulación no lo sustituye.
