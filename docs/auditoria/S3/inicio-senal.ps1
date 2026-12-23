# Inicios del audio continuo con un barrido de frecuencia: cada milisegundo es
# distinto, asi que se sabe cual falta. Lo lanza inicio-senal.py dentro de Captura.
param([Parameter(Mandatory)][string]$Wav, [int]$Times = 8, [double]$Gap = 0.4, [double]$Volume = 0.3, [switch]$Cold)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\..\..\lib\ReadAloud.Audio.cs')))
$p = $null
foreach ($i in 1..$Times) {
    # Cold: un dispositivo nuevo en cada inicio, como la primera lectura.
    if ($null -eq $p -or $Cold) { if ($p) { $p.Dispose() }; $p = New-Object ReadAloud.PcmStream -ArgumentList @(, $null) }
    $p.Volume = $Volume; $p.Open([uri]$Wav); $t = [Diagnostics.Stopwatch]::StartNew(); $p.Play()
    while (!$p.Ended -and $t.ElapsedMilliseconds -lt 6000) { Start-Sleep -Milliseconds 10 }
    "inicio $i ms=$($t.ElapsedMilliseconds) reaperturas=$($p.Reopens) $($p.LastError)"
    Start-Sleep -Milliseconds ([int]($Gap * 1000))
}
$p.Dispose()
