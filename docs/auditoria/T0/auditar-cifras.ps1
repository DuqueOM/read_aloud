param([Parameter(Mandatory)][string]$Raiz, [Parameter(Mandatory)][string]$Python, [switch]$SoloTexto)
$ErrorActionPreference = 'Stop'
$Raiz = (Resolve-Path $Raiz).Path
. "$Raiz/lib/ReadAloud.Text.ps1"
$casos = Import-Csv "$PSScriptRoot/cifras.tsv" -Delimiter "`t" -Encoding utf8
$filas = foreach ($caso in $casos) {
    foreach ($motor in 'piper','qwen') {
        $plan = Build-SpeechPlan -Text $caso.texto -Requested $caso.idioma -Engine $motor
        $partes = @($plan.Chunks | ForEach-Object { [pscustomobject]@{texto=$_.Text; idioma=$_.Lang} })
        if (!$partes.Count) { throw "Sin fragmentos: $($caso.id)" }
        [pscustomobject]@{id=$caso.id; idioma=$caso.idioma; motor=$motor; texto=$caso.texto; partes=$partes}
    }
}
$OutputEncoding = [Text.UTF8Encoding]::new($false)
$argsPython = @('-X','utf8','-B',"$PSScriptRoot/cifras.py","$Raiz/lib")
if ($SoloTexto) { $argsPython = @('-I','-S','-B','-X','utf8',"$PSScriptRoot/cifras.py",'--solo-texto',$Raiz) }
$salida = ConvertTo-Json -InputObject @($filas) -Depth 5 -Compress | & $Python @argsPython
if ($LASTEXITCODE -or $salida.Count -ne $filas.Count) { throw 'Fallo la comparacion' }
$salida | ForEach-Object { $_ | ConvertFrom-Json }
