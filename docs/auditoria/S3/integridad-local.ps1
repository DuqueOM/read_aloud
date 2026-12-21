# Ensayo de disco sin dispositivos, procesos de voz ni dependencias externas.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../../..").Path
. "$root/lib/ReadAloud.Core.ps1"
. "$root/lib/ReadAloud.Cache.ps1"
$folder = Join-Path ([IO.Path]::GetTempPath()) ('ra-wav-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($folder)
$script:count = 0
function Confirm-WavCase($ok, $description) {
    if (!$ok) { throw $description }
    $script:count++
}
try {
    $src = Join-Path $folder 'src.wav'
    $dst = Join-Path $folder 'dst.wav'
    $key = 'test'
    $cached = Get-AudioCachePath $folder $key
    # Mono PCM16, 8 kHz. Un segundo con 16000 bytes de silencio.
    $bytes = New-Object byte[] 16044
    foreach ($pair in @(@(0,'RIFF'),@(8,'WAVEfmt '),@(36,'data'))) {
        [Text.Encoding]::ASCII.GetBytes($pair[1]).CopyTo($bytes,$pair[0])
    }
    foreach ($pair in @(@(4,16036),@(16,16),@(20,65537),@(24,8000),@(28,16000),@(32,1048578),@(40,16000))) {
        [BitConverter]::GetBytes([int]$pair[1]).CopyTo($bytes,$pair[0])
    }
    foreach ($pair in @(@(4,16035),@(16,15),@(22,0),@(24,0),@(28,8000),@(32,0),@(34,8),@(40,15999),@(40,16001))) {
        $bad = $bytes.Clone()
        [BitConverter]::GetBytes([int]$pair[1]).CopyTo($bad,$pair[0])
        [IO.File]::WriteAllBytes($src,$bad)
        Confirm-WavCase ((Get-WavDuration $src) -eq 0) "cabecera $pair"
    }
    [IO.File]::WriteAllBytes($src,$bytes)
    Confirm-WavCase ((Get-WavDuration $src) -eq 1) 'duracion original'
    Confirm-WavCase (Save-AudioToCache $src $folder $key) 'primera escritura'
    Confirm-WavCase ((Add-WavSilence $src 0.25) -eq 0.25) 'pausa'
    Confirm-WavCase ((Get-WavDuration $src) -eq 1.25) 'duracion con pausa'
    $lock = [IO.File]::Open($cached,'Open','Read','None')
    try { Confirm-WavCase (!(Save-AudioToCache $src $folder $key)) 'destino bloqueado' }
    finally { $lock.Dispose() }
    Confirm-WavCase ((Get-WavDuration $cached) -eq 1) 'conserva anterior'
    Confirm-WavCase (Save-AudioToCache $src $folder $key) 'reemplazo'
    Confirm-WavCase (Copy-AudioFromCache $folder $key $dst 5) 'lectura'
    Confirm-WavCase ((Get-WavDuration $dst) -eq 1.25) 'copia renovada'
    Confirm-WavCase ([IO.Directory]::GetFiles($folder,'*.part').Count -eq 0) 'sin parciales'
    "OK $script:count comprobaciones WAV y cache"
} finally {
    foreach ($name in 'src.wav','dst.wav','test.wav') { [IO.File]::Delete((Join-Path $folder $name)) }
    [IO.Directory]::Delete($folder,$false)
}
