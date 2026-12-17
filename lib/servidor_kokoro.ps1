# La voz Kokoro, en un proceso que se queda abierto y habla el protocolo de
# Piper con --json-input: por cada linea {"text","output_file","lang"} escribe
# el WAV e imprime su ruta (una linea vacia si no pudo). Termina cuando se le
# cierra la entrada. Corre en la carpeta de Piper, que tiene espeak-ng-data.
param(
    [Parameter(Mandatory)][string]$ModelDir,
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
# El numero de cada voz en voices.bin y su pronunciacion en espeak-ng: Dora
# (espanol de America) y Heart (ingles de Estados Unidos).
$voces = @{ es = @(28, 'es-419'); en = @(3, 'en-us') }
# Sola sale 9 dB por debajo de Piper y 5 de la voz propia: se sube 5 dB, para
# que el volumen no salte al pasar de una a otra.
$ganancia = 1.78
$motor = New-Object ReadAloud.Kokoro($carpetaPiper, $ModelDir, $voces.es[0], $Threads)

while ($null -ne ($linea = $entrada.ReadLine())) {
    if (-not $linea.Trim()) { continue }
    $hecho = ''
    try {
        $o = $linea | ConvertFrom-Json
        $voz = $voces[[string]$o.lang]
        if ($null -eq $voz) { throw ('sin voz para {0}' -f $o.lang) }
        $onda = $motor.Say([string]$o.text, $voz[0], $voz[1], [single]1.0)
        [void][ReadAloud.Kokoro]::Save([string]$o.output_file, $onda, 0.05, $SentenceSilence, $ganancia)
        $hecho = [string]$o.output_file
    } catch {
        [Console]::Error.WriteLine($_.Exception.Message)
    }
    $salida.WriteLine($hecho)
}
$motor.Dispose()
