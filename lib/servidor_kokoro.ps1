# La voz Kokoro, en un proceso que se queda abierto y habla el protocolo de
# Piper con --json-input: por cada linea {"text","output_file","lang"} escribe
# el WAV e imprime su ruta (una linea vacia si no pudo). Termina cuando se le
# cierra la entrada. Corre en la carpeta de Piper, que tiene espeak-ng-data.
param(
    [Parameter(Mandatory)][string]$ModelDir,
    [double]$LengthScale = 1.0,
    [double]$SentenceSilence = 0.36,
    [int]$Threads = 0
)

$ErrorActionPreference = 'Stop'
$carpetaPiper = (Get-Location).ProviderPath
[Environment]::CurrentDirectory = $carpetaPiper
$utf8 = New-Object Text.UTF8Encoding($false)
$entrada = New-Object IO.StreamReader([Console]::OpenStandardInput(), $utf8)
$salida = New-Object IO.StreamWriter([Console]::OpenStandardOutput(), $utf8)
$salida.AutoFlush = $true

Add-Type -Path (Join-Path $PSScriptRoot 'ReadAloud.Kokoro.cs')
# Los nucleos de verdad, hasta 4: con mas hilos no va mas rapido.
if ($Threads -le 0) { $Threads = [Math]::Max(1, [Math]::Min(4, [int]([Environment]::ProcessorCount / 2))) }
$voces = @{ es = @('ef_dora', 'es-419'); en = @('af_heart', 'en-us') }
$motor = New-Object ReadAloud.Kokoro($carpetaPiper, $ModelDir, $voces.es[0], $Threads)

while ($null -ne ($linea = $entrada.ReadLine())) {
    if (-not $linea.Trim()) { continue }
    $hecho = ''
    try {
        $o = $linea | ConvertFrom-Json
        $voz = $voces[[string]$o.lang]
        if ($null -eq $voz) { throw ('sin voz para {0}' -f $o.lang) }
        $onda = $motor.Say([string]$o.text, $voz[0], $voz[1], [single](1.0 / $LengthScale))
        [void][ReadAloud.Kokoro]::Save([string]$o.output_file, $onda, 0.05, $SentenceSilence, 0)
        $hecho = [string]$o.output_file
    } catch {
        [Console]::Error.WriteLine($_.Exception.Message)
    }
    $salida.WriteLine($hecho)
}
$motor.Dispose()
