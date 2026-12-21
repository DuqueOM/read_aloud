#
# Detiene la lectura en curso.
#
# Manda la orden al proceso residente, que corta el audio y esconde el
# reproductor. Si no responde, no se cierran procesos por nombre.

$ErrorActionPreference = 'SilentlyContinue'

. (Join-Path $PSScriptRoot 'lib\ReadAloud.Core.ps1')

$paths = Get-ReadAloudPaths
$answer = Send-ReadAloudCommand -PipeName $paths.PipeName -Command @{ cmd = 'stop' } -TimeoutMs 400

if ($null -ne $answer) { exit 0 }

Write-Warning 'No se pudo contactar con el lector. No se han cerrado otros procesos.'
exit 1
