# Tira continua y cambio de velocidad con senal sintetica. No abre ningun dispositivo.
param([string]$Root = (Resolve-Path "$PSScriptRoot/../../..").Path)
$ErrorActionPreference = 'Stop'
$compila = [Diagnostics.Stopwatch]::StartNew()
Add-Type -Path "$Root/lib/ReadAloud.Audio.cs"
$compila.Stop()
# Medidas en C#: en PowerShell 5.1 recorrer muestras una a una tarda minutos.
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.IO;
public static class Senal {
    public static short[] Tono(int rate, double hz, double seconds, double phase) {
        short[] x = new short[(int)(rate * seconds)];
        for (int i = 0; i < x.Length; i++) x[i] = (short)(9000 * Math.Sin(phase + 2 * Math.PI * hz * i / rate));
        return x;
    }
    public static void Wav(string path, int rate, short[] x, int from, int count) {
        using (BinaryWriter w = new BinaryWriter(File.Create(path))) {
            w.Write(0x46464952); w.Write(36 + count * 2); w.Write(0x45564157); w.Write(0x20746d66); w.Write(16);
            w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
            w.Write(0x61746164); w.Write(count * 2);
            for (int i = 0; i < count; i++) w.Write(x[from + i]);
        }
    }
    public static double Hz(short[] x, int rate) {
        int n = 0; int first = -1, last = 0;
        for (int i = 1; i < x.Length; i++) if (x[i - 1] < 0 && x[i] >= 0) { if (first < 0) first = i; else n++; last = i; }
        return n * (double)rate / (last - first);
    }
    // Mayor salto entre muestras vecinas: una union mal hecha se nota aqui.
    public static int Salto(short[] x) { int m = 0; for (int i = 1; i < x.Length; i++) m = Math.Max(m, Math.Abs(x[i] - x[i - 1])); return m; }
    public static bool Igual(short[] a, short[] b) {
        if (a.Length != b.Length) return false;
        for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
        return true;
    }
}
'@
$script:checks = 0
function Confirm-Result($Ok, $Label) { if (!$Ok) { throw $Label }; $script:checks++ }
function Read-All($Tape, $Speed) {
    $tempo = New-Object ReadAloud.PcmTempo($Tape, 0)
    $out = New-Object 'Collections.Generic.List[int16]'
    $block = New-Object 'int16[]' $tempo.Hop
    while ($n = $tempo.Next($block, $Speed)) {
        if ($n -eq $block.Length) { $out.AddRange($block) } else { $out.AddRange([int16[]]$block[0..($n - 1)]) }
    }
    Confirm-Result ([Math]::Abs($tempo.Position - $Tape.Length) -lt 1) 'llega al final'
    return , $out.ToArray()
}
$dir = Join-Path ([IO.Path]::GetTempPath()) ('ra-continuo-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
try {
    foreach ($rate in 16000, 22050, 24000, 44100, 48000) {
        # Un solo tono repartido en cuatro archivos de tamano irregular.
        $all = [Senal]::Tono($rate, 220, 4, 0)
        $tape = New-Object ReadAloud.PcmTape
        $at = 0; $k = 0
        foreach ($part in 0.31, 0.013, 0.4, 0.277) {
            $count = [Math]::Min([int]($all.Length * $part), $all.Length - $at)
            if ($k -eq 3) { $count = $all.Length - $at }
            $file = Join-Path $dir "$rate-$k.wav"
            [Senal]::Wav($file, $rate, $all, $at, $count)
            Confirm-Result ([Math]::Abs($tape.Add($file) - $at / $rate) -lt 1e-9) 'comienzo de cada frase'
            $at += $count; $k++
        }
        Confirm-Result ([Senal]::Igual($all, (Read-All $tape 1.0))) "1x exacto a $rate"
        $natural = [Senal]::Salto($all)
        foreach ($speed in 0.5, 0.75, 0.9, 1.1, 1.25, 1.5, 1.75, 2.0) {
            $out = Read-All $tape $speed
            $off = [Math]::Abs($out.Length / $rate - 4 / $speed)
            # Limite del metodo: los ultimos 55 ms salen sin estirar, la busqueda
            # mueve hasta 15 y el tramo anterior (40) deja su propio desfase.
            Confirm-Result ($off -le 0.055 * [Math]::Abs(1 / $speed - 1) + 0.016 + 0.04 * [Math]::Abs($speed - 1)) "duracion $rate $speed $off"
            Confirm-Result ([Math]::Abs([Senal]::Hz($out, $rate) - 220) -lt 2.5) "tono $rate $speed $([Senal]::Hz($out, $rate))"
            Confirm-Result ([Senal]::Salto($out) -le 1.6 * $natural) "chasquido $rate $speed $([Senal]::Salto($out)) de $natural"
            for ($i = 0; $i -lt 40; $i++) { if ($out[$i] -ne $all[$i]) { throw 'pierde el principio' } }
            $script:checks++
        }
        # La memoria no crece con la lectura: solo queda lo cercano.
        $tape.Keep(0)
        Confirm-Result ($tape.LoadedParts -le 4) 'carga cercana'
        $tape.Keep(60 * $rate)
        Confirm-Result ($tape.LoadedParts -eq 0) 'suelta lo oido'
    }
    # Anadir mientras se lee: sin muestras perdidas ni repetidas.
    $rate = 24000
    $all = [Senal]::Tono($rate, 180, 1.5, 0)
    [Senal]::Wav("$dir/a.wav", $rate, $all, 0, 20000); [Senal]::Wav("$dir/b.wav", $rate, $all, 20000, 16000)
    $tape = New-Object ReadAloud.PcmTape
    [void]$tape.Add("$dir/a.wav")
    $tempo = New-Object ReadAloud.PcmTempo($tape, 0)
    $block = New-Object 'int16[]' $tempo.Hop
    $got = New-Object 'Collections.Generic.List[int16]'
    while ($n = $tempo.Next($block, 1.0)) { $got.AddRange([int16[]]$block[0..($n - 1)]) }
    [void]$tape.Add("$dir/b.wav")
    while ($n = $tempo.Next($block, 1.0)) { $got.AddRange([int16[]]$block[0..($n - 1)]) }
    Confirm-Result ([Senal]::Igual($all, $got.ToArray())) 'frase anadida tras agotarse la cola'
    # Cambio de velocidad en marcha, sin saltos en la onda.
    $tape = New-Object ReadAloud.PcmTape
    [void]$tape.Add("$dir/a.wav"); [void]$tape.Add("$dir/b.wav")
    $tempo = New-Object ReadAloud.PcmTempo($tape, 0)
    $got = New-Object 'Collections.Generic.List[int16]'; $i = 0
    while ($n = $tempo.Next($block, @(1.0, 0.9, 1.5, 1.0, 0.75)[[Math]::Floor($i++ / 6) % 5])) { $got.AddRange([int16[]]$block[0..($n - 1)]) }
    Confirm-Result ([Senal]::Salto($got.ToArray()) -le 1.6 * [Senal]::Salto($all)) 'cambio de velocidad'
    # Formatos que no son de esta tira se rechazan y la lectura sigue por WPF.
    [Senal]::Wav("$dir/otro.wav", 22050, $all, 0, 5000)
    Confirm-Result ($tape.Add("$dir/otro.wav") -eq -1) 'otra frecuencia'
    $raw = [IO.File]::ReadAllBytes("$dir/b.wav")
    foreach ($case in 'corto', 'estereo', 'truncado') {
        $bad = [byte[]]$raw.Clone()
        if ($case -eq 'corto') { $bad = $bad[0..39] } elseif ($case -eq 'estereo') { $bad[22] = 2 } else { $bad = $bad[0..999] }
        [IO.File]::WriteAllBytes("$dir/malo.wav", $bad)
        Confirm-Result ((New-Object ReadAloud.PcmTape).Add("$dir/malo.wav") -eq -1) $case
    }
    "OK $script:checks controles de audio continuo, compilar $($compila.ElapsedMilliseconds) ms"
} finally { [IO.Directory]::Delete($dir, $true) }
