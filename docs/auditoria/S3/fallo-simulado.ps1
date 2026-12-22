# El audio continuo falla en un momento elegido, con un dispositivo simulado: no
# suena nada ni se abre la salida del equipo. La senal es una rampa, asi que cada
# muestra dice su sitio. Mide por separado lo entregado al dispositivo, lo que
# este llego a dar por sonado y el punto en que sigue el reproductor de archivos.
# No dice que se oye: eso depende ademas de Windows, del dispositivo y del
# reproductor.
param([string]$Root = (Resolve-Path "$PSScriptRoot/../../..").Path, [switch]$Detail)
$ErrorActionPreference = 'Stop'
$codigo = [IO.File]::ReadAllText("$Root/lib/ReadAloud.Audio.cs") + @'

namespace ReadAloud
{
    // Va al ritmo de un reloj. Guarda lo que se le entrega.
    public sealed class FakeDevice : IPcmDevice
    {
        readonly Stopwatch clock = new Stopwatch();
        readonly Case c;
        readonly List<short> given = new List<short>();
        readonly Queue<long> ends = new Queue<long>();
        long basis; double before;
        public int Rate { get; private set; }
        public FakeDevice(int rate, Case c)
        {
            if (c.Returns) c.Gone = false; else if (c.Gone) throw new InvalidOperationException("sin dispositivo");
            Rate = rate; this.c = c; c.Device = this;
        }
        public long Now { get { return Math.Min(given.Count - basis, (long)((before + clock.Elapsed.TotalSeconds) * Rate)); } }
        void Check(string where)
        {
            // Se rompe en cuanto suena la muestra elegida.
            if (c.FailAt > 0 && !c.Gone && c.Heard + Math.Max(0, Now) >= c.FailAt && (c.Mode == where || c.Mode == "todo"))
                { Freeze(); c.Gone = true; }
            if (c.Gone) throw new InvalidOperationException("fallo simulado");
        }
        void Freeze() { long n = Math.Max(0, Now); for (long i = basis; i < basis + n; i++) c.Sounded.Add(given[(int)i]); basis = given.Count; before = 0; clock.Reset(); c.Heard += n; c.Given = given.Count; }
        public bool HasRoom { get { while (ends.Count > 0 && ends.Peek() <= basis + Now) ends.Dequeue(); return ends.Count < 5; } }
        public long Played { get {
            if (c.Mode == "parado" && c.Heard + Now >= c.FailAt) { before = (c.FailAt - c.Heard) / (double)Rate; clock.Reset(); c.Stuck = true; }
            Check("posicion"); return Math.Max(0, Now); } }
        public void Write(short[] s, int n)
        {
            Check("escribir");
            for (int i = 0; i < n; i++) given.Add(s[i]);
            ends.Enqueue(given.Count);
            if (!clock.IsRunning && !paused && !c.Stuck) clock.Start();
        }
        bool paused;
        public void Pause() { Check("pausa"); clock.Stop(); paused = true; }
        public void Restart() { Check("seguir"); paused = false; clock.Start(); }
        public void Reset() { Check("vaciar"); Freeze(); ends.Clear(); paused = false; }
        public void Dispose() { if (!c.Gone) Freeze(); if (c.Stuck) c.Gone = true; }
    }

    public sealed class Case
    {
        public string Name, Mode, A, B, Rest; public double Speed; public long FailAt; public int Rate, Jump = -1; public bool PauseFirst, Returns, Other;
        public volatile bool Gone, Stuck; public FakeDevice Device; public long Heard, Given; public List<short> Sounded = new List<short>();
        public bool Failed, Ended; public double At, RestStart; public int LastSample, FirstSample;
        public void Run()
        {
            ManualResetEvent done = new ManualResetEvent(false);
            PcmStream p = new PcmStream(null, delegate(int r) { return new FakeDevice(r, this); });
            p.MediaFailed += delegate { Failed = true; done.Set(); };
            p.MediaEnded += delegate { Ended = true; done.Set(); };
            p.SpeedRatio = Speed; p.Open(new Uri(A)); p.Append(B); p.Play();
            if (PauseFirst) { Thread.Sleep(250); p.Pause(); Thread.Sleep(300); p.Play(); }
            if (Jump >= 0) { Thread.Sleep(250); p.Position = TimeSpan.FromSeconds(Jump / (double)Rate); }
            if (Other) { Thread.Sleep(250); p.Open(new Uri(B)); FailAt = 1; p.Play(); }
            done.WaitOne(15000);
            At = p.Position.TotalSeconds;
            // Al cerrar, lo ultimo que habia sonado queda anotado.
            p.Dispose();
            LastSample = Sounded.Count == 0 ? -1 : Sounded[Sounded.Count - 1];
            if (Failed)
            {
                RestStart = PcmTape.Cut(A, At, Rest);
                PcmTape t = new PcmTape(); t.Add(Rest);
                short[] one = new short[1]; int skip = Rate * 3 / 1000; t.Read(skip, one, 0, 1);
                FirstSample = one[0] - skip;
            }
        }
        public static void RunAll(Case[] all)
        {
            List<Thread> ts = new List<Thread>();
            foreach (Case c in all) { Thread t = new Thread(c.Run); t.Start(); ts.Add(t); }
            foreach (Thread t in ts) t.Join();
        }
        public static void Ramp(string path, int rate, int from, int count)
        {
            using (BinaryWriter w = new BinaryWriter(File.Create(path)))
            {
                w.Write(0x46464952); w.Write(36 + count * 2); w.Write(0x45564157); w.Write(0x20746d66); w.Write(16);
                w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
                w.Write(0x61746164); w.Write(count * 2);
                for (int i = 0; i < count; i++) w.Write((short)(from + i));
            }
        }
    }
}
'@
Add-Type -TypeDefinition $codigo
$script:checks = 0
function Confirm-Result($Ok, $Label) { if (!$Ok) { throw $Label }; $script:checks++ }
$rate = 8000; $n = 24000     # 3 s a 8 kHz: cabe en 16 bits con una muestra por valor
$dir = Join-Path ([IO.Path]::GetTempPath()) ('ra-fallo-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
try {
    $a = "$dir\a.wav"; $b = "$dir\b.wav"
    [ReadAloud.Case]::Ramp($a, $rate, 1, $n); [ReadAloud.Case]::Ramp($b, $rate, 1 + $n, 4000)
    $casos = New-Object Collections.Generic.List[ReadAloud.Case]
    $k = 0
    function Add-Case($Nombre, $Modo, $Velocidad, $Punto, [switch]$Pausa, $Salto = -1) {
        $c = New-Object ReadAloud.Case
        $c.Name = $Nombre; $c.Mode = $Modo; $c.Speed = $Velocidad; $c.Rate = $rate; $c.A = $a; $c.B = $b; $c.Rest = "$dir\r$($script:k).wav"; $script:k++
        # FailAt cuenta muestras de salida: a otra velocidad son otras de la frase.
        $c.FailAt = [long]($Punto * $rate / $Velocidad); $c.PauseFirst = [bool]$Pausa; $c.Jump = $Salto
        $casos.Add($c)
    }
    foreach ($v in 1.0, 0.75, 0.9, 1.25, 1.5, 2.0) {
        foreach ($p in 0.08, 1.4, 2.8) { foreach ($m in 'posicion', 'escribir') { Add-Case "$m en $p s a $v" $m $v $p } }
    }
    foreach ($v in 1.0, 1.5) {
        Add-Case "parado en 1.4 s a $v" 'parado' $v 1.4
        Add-Case "tras una pausa a $v" 'todo' $v 1.4 -Pausa
        Add-Case "tras un salto a $v" 'todo' $v 0.9 -Salto 12000
        Add-Case "sin fallo a $v" 'nada' $v 0
    }
    # El dispositivo se va justo al abrir otro archivo, y vuelve.
    Add-Case 'otro archivo' 'vaciar' 1.0 0
    $otro = $casos[$casos.Count - 1]; $otro.Other = $true; $otro.Returns = $true
    [ReadAloud.Case]::RunAll($casos.ToArray())
    $peor = @{}
    foreach ($c in $casos) {
        if ($c.Other) {
            $nuevo = @($c.Sounded.ToArray() | Where-Object { $_ -gt $n })
            Confirm-Result ($c.Ended -and $nuevo.Count -eq 4000 -and $c.Sounded.Count -lt 8000 -and $c.LastSample -eq $n + 4000) "$($c.Name): suena el nuevo y no el de antes ($($c.Sounded.Count), $($nuevo.Count))"
            continue
        }
        if ($c.Mode -eq 'nada') {
            Confirm-Result ($c.Ended -and !$c.Failed) "$($c.Name): termina"
            # Lo primero y lo ultimo de la lectura se entregan: nada falta al empezar.
            Confirm-Result ($c.Sounded[0] -eq 1 -and $c.LastSample -eq ($n + 4000)) "$($c.Name): entero, de $($c.Sounded[0]) a $($c.LastSample)"
            if ($c.Speed -eq 1.0) { Confirm-Result ($c.Sounded.Count -eq $n + 4000) "$($c.Name): $($c.Sounded.Count) muestras" }
            continue
        }
        Confirm-Result ($c.Failed -and !$c.Ended) "$($c.Name): avisa del fallo"
        # Positivo: falta; negativo: se repite. A mas de 1x, cada tramo de 40 ms
        # ya se salta parte de la frase: hasta ese tramo no es una perdida.
        $c.Name -match '^(\w+)' | Out-Null
        $ms = ($c.FirstSample - ($c.LastSample + 1)) * 1000 / $rate
        if ($Detail) { '{0,-28} entregadas {1,6}, sonadas {2,6}, cola {3,4} ms, sigue en {4:N3} s, desfase {5,6:N1} ms' -f $c.Name, $c.Given, $c.Sounded.Count, [int](($c.Given - $c.Sounded.Count) * 1000 / $rate), $c.RestStart, $ms }
        $g = $(if ($c.Speed -eq 1.0) { '1x' } else { 'otra velocidad' })
        if ($null -eq $peor[$g]) { $peor[$g] = @(0.0, 0.0) }
        $peor[$g][0] = [Math]::Min($peor[$g][0], $ms); $peor[$g][1] = [Math]::Max($peor[$g][1], $ms)
    }
    foreach ($g in '1x', 'otra velocidad') { '{0}: repite hasta {1:N1} ms y faltan hasta {2:N1} ms' -f $g, -$peor[$g][0], $peor[$g][1] }
    $script:peor = $peor
    Confirm-Result ($peor['1x'][0] -ge -150 -and $peor['1x'][1] -le 1) 'a 1x no falta nada y repite menos de 150 ms'
    Confirm-Result ($peor['otra velocidad'][0] -ge -170 -and $peor['otra velocidad'][1] -le 60) 'a otra velocidad'
    "OK $script:checks controles del fallo a mitad de frase, $($casos.Count) casos"
} finally { [IO.Directory]::Delete($dir, $true) }
