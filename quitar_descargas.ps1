#
# quitar_descargas.ps1
# Borra lo que bajo setup.ps1 (voces, Kokoro, traductores y diccionarios) y deja
# lo que alguien agrego a mano en esas carpetas. Lo usa el desinstalador, cuando
# todavia estan los catalogos de config\ que dicen que es de quien.
#
#   .\quitar_descargas.ps1                    Borra lo descargado de esta copia
#   .\quitar_descargas.ps1 -ListOnly          Muestra que borraria y que no
#
# El motor (bin) lo borra el desinstalador; runtime y config no se tocan.

[CmdletBinding()]
param([switch]$ListOnly)

$ErrorActionPreference = 'Stop'
foreach ($m in 'Core', 'Languages', 'Dictionary', 'Voices', 'Components') { . (Join-Path $PSScriptRoot "lib\ReadAloud.$m.ps1") }

$rutas = Get-ReadAloudPaths
$datos = @{
    Paths            = $rutas
    Catalog          = Import-LanguageCatalog -Path (Join-Path $rutas.ConfigDir 'idiomas.psd1')
    TranslateCatalog = Read-PowerShellDataFile -Path (Join-Path $rutas.ConfigDir 'traduccion.psd1')
}
$r = Remove-DownloadedItems @datos -ListOnly:$ListOnly
if ($r.Failed.Count -and -not $ListOnly) {
    # Un proceso recien cerrado tarda un momento en soltar sus archivos.
    Start-Sleep -Milliseconds 1500
    $r = Remove-DownloadedItems @datos
}
foreach ($f in $r.Removed) { "borrado: $f" }
foreach ($f in $r.Kept) { "se queda: $f" }
foreach ($f in $r.Failed) { "no se pudo borrar: $f" }
exit $(if ($r.Failed.Count) { 1 } else { 0 })
