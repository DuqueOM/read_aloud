param([string]$Raiz = "$PSScriptRoot/../../..")
$ErrorActionPreference = 'Stop'
$rows = & "$PSScriptRoot/auditar-cifras.ps1" -Raiz $Raiz -Python python -SoloTexto
if ($rows.Count -ne 128) { throw "Total inesperado: $($rows.Count)" }
$changes = Import-Csv "$PSScriptRoot/diferencias-cifras.csv" -Encoding utf8
if ($changes.Count -ne 11) { throw "Faltan referencias" }
foreach ($change in $changes) {
    $matchesFound = @($rows | Where-Object {
        $_.id -ceq $change.id -and $_.idioma -ceq $change.idioma -and
        $_.motor -ceq $change.motor -and $_.texto -ceq $change.texto
    })
    if ($matchesFound.Count -ne 1 -or $matchesFound[0].final -cne $change.final) {
        throw "$($change.id) $($change.idioma): $($matchesFound.final) != $($change.final)"
    }
}
"OK $($rows.Count) planes, $($changes.Count) referencias en $((Resolve-Path $Raiz).Path)"
