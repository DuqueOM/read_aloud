// Ejecuta un programa y mide lo que Windows recibe de el y de sus hijos.
// Uso: Captura.exe programa argumentos...   Sin microfono. Solo guarda el audio si CAPTURA_WAV da la ruta.
// CAPTURA_WAV2 guarda una segunda captura independiente del mismo proceso: si no falta lo mismo en las dos, lo perdio la medida.
// Informa de cada tramo con senal: inicio, duracion y mayor hueco interior.
using System.Diagnostics;
using System.Runtime.InteropServices;
using NAudio.CoreAudioApi;
using NAudio.Wave;

const int rate = 48000;
var pcm = new List<short>(rate * 120);
object gate = new();
using var recorder = new WasapiRecorderBuilder()
    .WithProcessLoopback((uint)Environment.ProcessId, ProcessLoopbackMode.IncludeTargetProcessTree)
    .WithFormat(new WaveFormat(rate, 16, 2)).BuildAsync().GetAwaiter().GetResult();
recorder.DataAvailable += (buffer, flags, _, _) =>
{
    var data = MemoryMarshal.Cast<byte, short>(buffer);
    bool silent = (flags & AudioClientBufferFlags.Silent) != 0;
    lock (gate)
        for (int i = 0; i < data.Length; i += 2) pcm.Add(silent ? (short)0 : data[i]);
};
var pcm2 = new List<short>(rate * 120);
string path2 = Environment.GetEnvironmentVariable("CAPTURA_WAV2") ?? "";
WasapiRecorder? second = null;
if (path2.Length > 0)
{
    second = new WasapiRecorderBuilder()
        .WithProcessLoopback((uint)Environment.ProcessId, ProcessLoopbackMode.IncludeTargetProcessTree)
        .WithFormat(new WaveFormat(rate, 16, 2)).BuildAsync().GetAwaiter().GetResult();
    second.DataAvailable += (buffer, flags, _, _) =>
    {
        var data = MemoryMarshal.Cast<byte, short>(buffer);
        bool silent = (flags & AudioClientBufferFlags.Silent) != 0;
        lock (pcm2)
            for (int i = 0; i < data.Length; i += 2) pcm2.Add(silent ? (short)0 : data[i]);
    };
    second.StartRecording();
}
recorder.StartRecording();
var info = new ProcessStartInfo(args[0]) { UseShellExecute = false };
foreach (string a in args.Skip(1)) info.ArgumentList.Add(a);
using var child = Process.Start(info)!;
child.WaitForExit();
Thread.Sleep(300);
recorder.StopRecording();
if (second is not null)
{
    second.StopRecording();
    short[] y;
    lock (pcm2) y = pcm2.ToArray();
    using var file = new WaveFileWriter(path2, new WaveFormat(rate, 16, 1));
    file.WriteSamples(y, 0, y.Length);
    second.Dispose();
}

short[] x;
lock (gate) x = pcm.ToArray();
if (Environment.GetEnvironmentVariable("CAPTURA_WAV") is { Length: > 0 } path)
    using (var file = new WaveFileWriter(path, new WaveFormat(rate, 16, 1))) file.WriteSamples(x, 0, x.Length);
int peak = x.Length == 0 ? 0 : x.Max(v => Math.Abs((int)v));
Console.WriteLine($"captura_ms={x.Length * 1000L / rate} pico={peak}");
if (peak < 30) { Console.WriteLine("sin senal"); return child.ExitCode == 0 ? 3 : child.ExitCode; }
// Un tramo termina con 30 ms seguidos por debajo del 10 % del pico.
int start = -1, last = 0, gap = 0; double total = 0;
void Close()
{
    double ms = (last - start + 1) * 1000.0 / rate;
    total += ms;
    Console.WriteLine($"tramo inicio_ms={start * 1000L / rate} dura_ms={ms:F1} hueco_max_ms={gap * 1000.0 / rate:F2}");
    start = -1; gap = 0;
}
for (int i = 0; i < x.Length; i++)
{
    if (Math.Abs((int)x[i]) >= peak / 10)
    {
        if (start < 0) start = i; else gap = Math.Max(gap, i - last - 1);
        last = i;
    }
    else if (start >= 0 && i - last > rate * 30 / 1000) Close();
}
if (start >= 0) Close();
Console.WriteLine($"total_ms={total:F1}");
return child.ExitCode;
