# Audio continuo con el dispositivo real y tonos tenues. Lanzar con Captura.exe
# y aislado.py. Casos: seguido, pausa, rapido, salto, wpf (referencia).
param([string]$Case = 'seguido', [double]$Speed = 1, [double]$Hold = 62, [string]$Log)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\..\tools\prueba_acotada.ps1')
Assert-BoundedTest
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$source = Join-Path $root 'lib\ReadAloud.Audio.cs'
if (![IO.File]::Exists($source)) { $source = Join-Path $root '..\..\..\lib\ReadAloud.Audio.cs' }
Add-Type -TypeDefinition ([IO.File]::ReadAllText($source))
Add-Type -TypeDefinition @'
using System; using System.IO;
public static class Tono {
    // Un solo tono de 750 Hz cortado en frases: si falta o sobra algo, se mide.
    public static void Wav(string path, int first, int count, int rate) {
        using (BinaryWriter w = new BinaryWriter(File.Create(path))) {
            w.Write(0x46464952); w.Write(36 + count * 2); w.Write(0x45564157); w.Write(0x20746d66); w.Write(16);
            w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
            w.Write(0x61746164); w.Write(count * 2);
            for (int i = 0; i < count; i++) w.Write((short)(500 * Math.Sin((first + i) * 2 * Math.PI * 750 / rate)));
        }
    }
}
'@
function Write-Result($Text) { if ($Log) { [IO.File]::AppendAllText($Log, "$Text`r`n") } else { $Text } }
$dir = Join-Path $root ('tmp-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
$rate = 24000
$clock = [Diagnostics.Stopwatch]::StartNew()
$p = $null
$p = New-Object ReadAloud.PcmStream -ArgumentList @(, $null)
try {
    $files = 0..11 | ForEach-Object { $f = Join-Path $dir "$_.wav"; [Tono]::Wav($f, $_ * 9600, 9600, $rate); $f }
    if ($Case -eq 'wpf') {
        # El relevo de siempre: dos MediaPlayer y MediaEnded en la interfaz.
        Add-Type -AssemblyName PresentationCore, WindowsBase
        $script:pl = @((New-Object Windows.Media.MediaPlayer), (New-Object Windows.Media.MediaPlayer))
        $script:i = 0; $script:files = $files
        $script:frame = New-Object Windows.Threading.DispatcherFrame
        foreach ($m in $pl) { $m.add_MediaEnded({
            $script:i++
            if ($script:i -ge $script:files.Count) { $script:frame.Continue = $false; return }
            $script:pl[$script:i % 2].Play()
            if ($script:i + 1 -lt $script:files.Count) { $script:pl[($script:i + 1) % 2].Open([uri]$script:files[$script:i + 1]) }
        }) }
        $pl[0].Open([uri]$files[0]); $pl[1].Open([uri]$files[1]); $pl[0].Play()
        [Windows.Threading.Dispatcher]::PushFrame($frame)
        return
    }
    $p.SpeedRatio = $Speed
    $p.Open([uri]$files[0])
    $next = 1
    $clock.Restart()
    $p.Play()
    $first = $null; $back = 0; $prev = 0.0
    $pausedAt = $null; $after = $null; $step = 0
    while (!$p.Ended) {
        # Las frases llegan de una en una mientras suena la anterior.
        $pos = $p.Position.TotalSeconds
        if ($null -eq $first -and $pos -gt 0) { $first = $clock.ElapsedMilliseconds }
        if ($pos -lt $prev - 0.0001 -and $Case -ne 'salto') { $back++ }
        $prev = $pos
        if ($next -lt 12 -and $pos -gt ($next - 1) * 0.4 - 0.2) {
            if ([Math]::Abs($p.Append($files[$next]) - $next * 0.4) -gt 1e-6) { throw 'comienzo' }
            $next++
        }
        if ($Case -eq 'pausa' -and $null -eq $pausedAt -and $pos -gt 2.0) {
            $p.Pause(); Start-Sleep -Milliseconds 150
            $pausedAt = $p.Position.TotalSeconds
            $w = [Diagnostics.Stopwatch]::StartNew(); $moved = 0
            while ($w.Elapsed.TotalSeconds -lt $Hold) {
                Start-Sleep -Milliseconds 250
                $moved = [Math]::Max($moved, [Math]::Abs($p.Position.TotalSeconds - $pausedAt))
            }
            $after = $p.Position.TotalSeconds
            $p.Play()
            Write-Result ("pausa {0:N1} s en {1:N4} s, movimiento {2:N6} s" -f $w.Elapsed.TotalSeconds, $pausedAt, $moved)
            if ($moved -gt 0 -or $after -ne $pausedAt) { throw 'la posicion se movio en pausa' }
        }
        if ($Case -eq 'rapido' -and $pos -gt 0.5 -and $step -lt 20) { $step++; $p.Pause(); Start-Sleep -Milliseconds 30; $p.Play() }
        if ($Case -eq 'salto' -and $step -lt 3 -and $pos -gt 1.0) { $step++; $p.Position = [timespan]::FromSeconds(0.2) }
        if ($clock.Elapsed.TotalSeconds -gt 30 + $Hold) { throw "sin final en $pos, $($p.LastError)" }
        Start-Sleep -Milliseconds 5
    }
    Start-Sleep -Milliseconds 200
    Write-Result ("{0} {1}x: primer avance {2} ms, fin {3:N3} s, retrocesos {4}, reaperturas {5}, en memoria {6} de 12 {7}" -f `
        $Case, $Speed, $first, $p.Position.TotalSeconds, $back, $p.Reopens, $p.LoadedParts, $p.LastError)
    if ($back -or $p.Reopens -or [Math]::Abs($p.Position.TotalSeconds - 4.8) -gt 0.001) { exit 1 }
} catch { Write-Result "FALLO $Case ${Speed}x: $_"; exit 1 }
finally { $p.Dispose(); [IO.Directory]::Delete($dir, $true) }
