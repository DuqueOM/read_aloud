#
# armar_indice_inverso.ps1
# Arma el indice inverso es-en del diccionario del panel (ADR 0017) con el
# wikdict-en-es.zip del catalogo, y lo deja comprimido para subirlo al release
# de datos (Origenes.DatosDiccionario de config\idiomas.psd1). Asi setup.ps1
# lo baja ya armado: armarlo tarda 21 s en un equipo normal y 6.5 min en uno
# lento (la prueba de la beta.1).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\armar_indice_inverso.ps1 `
#       -Zip C:\descargas\wikdict-en-es.zip -Salida C:\descargas\inverso
#
# El zip tiene que ser el del catalogo (mismo sha256). Escribe es-en.tsv y
# es-en.tsv.gz en Salida, y al final las lineas para Pares['es-en'].InversoArmado.
# Correrlo con Windows PowerShell 5.1, como el instalador.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Zip,
    [Parameter(Mandatory = $true)][string]$Salida
)

$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
. (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
. (Join-Path $raiz 'lib\ReadAloud.Dictionary.ps1')

$catalogo = Read-PowerShellDataFile -Path (Join-Path $raiz 'config\idiomas.psd1')
$indice = @(Get-DictionaryReverseIndexes -Catalog $catalogo -DictionaryDir 'x') | Where-Object { $_.Pair -eq 'es-en' } | Select-Object -First 1
if ($null -eq $indice) { throw 'El catalogo no pide el indice inverso es-en.' }
$origen = @(Get-DictionaryPieces -Catalog $catalogo) | Where-Object { $_.Pair -eq $indice.From } | Select-Object -First 1

$trabajo = Join-Path ([IO.Path]::GetTempPath()) ('indice_inverso_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
try {
    # Install-DictionaryPiece comprueba que el zip sea el del catalogo.
    Install-DictionaryPiece -ZipPath $Zip -Piece $origen -DictionaryDir $trabajo
    $i = @{ Pair = $indice.Pair; From = $indice.From; Path = (Join-Path $trabajo "inverso\$($indice.Pair).tsv") }
    New-Item -ItemType Directory -Path (Split-Path -Parent $i.Path) -Force | Out-Null
    $reloj = [Diagnostics.Stopwatch]::StartNew()
    $claves = Install-DictionaryReverseIndex -Index $i -Source $origen -DictionaryDir $trabajo
    $segundos = $reloj.Elapsed.TotalSeconds

    if (-not (Test-Path -LiteralPath $Salida)) { New-Item -ItemType Directory -Path $Salida -Force | Out-Null }
    $tsv = Join-Path $Salida "$($indice.Pair).tsv"
    $gz = $tsv + '.gz'
    Copy-Item -LiteralPath $i.Path -Destination $tsv -Force
    $entrada = [IO.File]::OpenRead($tsv)
    try {
        $salidaGz = [IO.File]::Create($gz)
        try {
            $comprimir = New-Object IO.Compression.GZipStream($salidaGz, [IO.Compression.CompressionLevel]::Optimal)
            try { $entrada.CopyTo($comprimir) } finally { $comprimir.Dispose() }
        } finally {
            $salidaGz.Dispose()
        }
    } finally {
        $entrada.Dispose()
    }
} finally {
    if (Test-Path -LiteralPath $trabajo) { Remove-Item -LiteralPath $trabajo -Recurse -Force -ErrorAction SilentlyContinue }
}

$shaTsv = (Get-FileHash -LiteralPath $tsv -Algorithm SHA256).Hash.ToLowerInvariant()
$shaGz = (Get-FileHash -LiteralPath $gz -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host ('{0}: {1} claves en {2:N1} s, {3} bytes, sha256 {4}' -f (Split-Path -Leaf $tsv), $claves, $segundos, (Get-Item -LiteralPath $tsv).Length, $shaTsv)
Write-Host ('{0}: {1} bytes, sha256 {2}' -f (Split-Path -Leaf $gz), (Get-Item -LiteralPath $gz).Length, $shaGz)
Write-Host ''
Write-Host 'Para config\idiomas.psd1, Pares[''es-en''].InversoArmado:'
Write-Host ("    Bytes       = {0}" -f (Get-Item -LiteralPath $gz).Length)
Write-Host ("    Sha256      = '{0}'" -f $shaGz)
Write-Host ("    Version     = {0}" -f $script:RA_DictReverseVersion)
Write-Host ("    DesdeSha256 = '{0}'" -f ([string]$origen.Sha256).ToLowerInvariant())
Write-Host ("    Claves      = {0}" -f $claves)
Write-Host ("    Sha256Tsv   = '{0}'" -f $shaTsv)
