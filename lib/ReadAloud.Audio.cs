// Salida de audio continua. Un solo flujo por lectura: las frases que se van
// generando se anaden al final (Append) mientras suena lo anterior, asi que
// entre una y otra no se abre ningun archivo ni interviene la interfaz.
// Se usa como un MediaPlayer de WPF (Open, Play, Pause, Position, MediaEnded),
// que sigue siendo el camino de respaldo. Sin bibliotecas aparte: winmm.dll.
// C# 5 y solo ASCII: lo compila tambien Windows PowerShell 5.1.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

namespace ReadAloud
{
    // Las frases de una lectura vistas como una sola tira de muestras. En
    // memoria solo estan las que se estan oyendo; el resto sigue en su WAV.
    public sealed class PcmTape
    {
        sealed class Part
        {
            public string Path;
            public long Start, DataOffset;
            public int Length;
            public short[] Samples;
        }

        readonly object gate = new object();
        readonly List<Part> parts = new List<Part>();
        long length;
        public int Rate { get; private set; }
        public long Length { get { lock (gate) return length; } }
        public int LoadedParts
        {
            get { lock (gate) { int n = 0; foreach (Part p in parts) if (p.Samples != null) n++; return n; } }
        }

        // Segundos en que empieza la frase anadida, o -1 si su formato no es el
        // de esta tira. Solo lee la cabecera.
        public double Add(string path)
        {
            int rate, count; long offset;
            if (!ReadHeader(path, out rate, out offset, out count)) return -1;
            lock (gate)
            {
                if (Rate != 0 && rate != Rate) return -1;
                Rate = rate;
                Part p = new Part();
                p.Path = path; p.Start = length; p.Length = count; p.DataOffset = offset;
                parts.Add(p);
                length += count;
                return p.Start / (double)rate;
            }
        }

        static bool ReadHeader(string path, out int rate, out long offset, out int count)
        {
            rate = 0; offset = 0; count = 0;
            using (FileStream f = Share(path))
            using (BinaryReader r = new BinaryReader(f))
            {
                if (f.Length < 46 || r.ReadUInt32() != 0x46464952) return false;
                r.ReadUInt32();
                if (r.ReadUInt32() != 0x45564157) return false;
                while (f.Position + 8 <= f.Length)
                {
                    uint id = r.ReadUInt32(), size = r.ReadUInt32();
                    if (size > f.Length - f.Position) return false;
                    if (id == 0x20746d66)
                    {
                        if (size < 16 || r.ReadUInt16() != 1 || r.ReadUInt16() != 1) return false;
                        rate = r.ReadInt32();
                        r.ReadInt32();
                        if (r.ReadUInt16() != 2 || r.ReadUInt16() != 16) return false;
                        f.Position += size - 16 + (size & 1);
                    }
                    else if (id == 0x61746164)
                    {
                        offset = f.Position;
                        count = (int)(size / 2);
                        return rate >= 8000 && rate <= 96000 && count > 0;
                    }
                    else f.Position += size + (size & 1);
                }
            }
            return false;
        }

        static FileStream Share(string path)
        {
            // Sin impedir que el residente borre el archivo al detener.
            return new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        }

        // Copia count muestras desde start. Fuera de la tira, silencio.
        public void Read(long start, short[] target, int at, int count)
        {
            Part[] list;
            lock (gate) list = parts.ToArray();
            Array.Clear(target, at, count);
            foreach (Part p in list)
            {
                long from = Math.Max(start, p.Start), to = Math.Min(start + count, p.Start + p.Length);
                if (from >= to) continue;
                Array.Copy(Load(p), from - p.Start, target, at + (from - start), to - from);
            }
        }

        static short[] Load(Part p)
        {
            short[] ready = p.Samples;
            if (ready != null) return ready;
            byte[] raw = new byte[p.Length * 2];
            using (FileStream f = Share(p.Path))
            {
                f.Position = p.DataOffset;
                int done = 0;
                while (done < raw.Length)
                {
                    int n = f.Read(raw, done, raw.Length - done);
                    if (n <= 0) throw new EndOfStreamException("WAV incompleto");
                    done += n;
                }
            }
            ready = new short[p.Length];
            Buffer.BlockCopy(raw, 0, ready, 0, raw.Length);
            p.Samples = ready;
            return ready;
        }

        // Lo que falta de una frase, en otro WAV que se oye desde el principio:
        // buscar un punto dentro del archivo con MediaPlayer no es exacto.
        // Devuelve el segundo en que empieza, o -1 si no se pudo.
        public static double Cut(string path, double from, string target)
        {
            PcmTape tape = new PcmTape();
            if (tape.Add(path) < 0) return -1;
            int rate = tape.Rate, all = (int)tape.Length;
            // Al menos 150 ms: de un archivo mas corto puede no llegar nada.
            int start = (int)Math.Max(0, Math.Min(Math.Round(from * rate), all - rate * 15 / 100));
            short[] rest = new short[all - start];
            tape.Read(start, rest, 0, rest.Length);
            // Entrada de 3 ms, para que el corte no suene a chasquido.
            int fade = start == 0 ? 0 : Math.Min(rate * 3 / 1000, rest.Length);
            for (int i = 0; i < fade; i++) rest[i] = (short)(rest[i] * i / fade);
            byte[] raw = new byte[rest.Length * 2];
            Buffer.BlockCopy(rest, 0, raw, 0, raw.Length);
            using (BinaryWriter w = new BinaryWriter(File.Create(target)))
            {
                w.Write(0x46464952); w.Write(36 + raw.Length); w.Write(0x45564157); w.Write(0x20746d66); w.Write(16);
                w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
                w.Write(0x61746164); w.Write(raw.Length); w.Write(raw);
            }
            return start / (double)rate;
        }

        // Carga lo que viene en los proximos segundos y suelta lo ya oido.
        public void Keep(long position)
        {
            Part[] list;
            lock (gate) list = parts.ToArray();
            foreach (Part p in list)
            {
                if (p.Start + p.Length < position - Rate || p.Start > position + 3L * Rate) p.Samples = null;
                else Load(p);
            }
        }
    }

    // Cambia la velocidad sin cambiar el tono (WSOLA): avanza por la tira al
    // ritmo pedido y une cada tramo donde la onda mas se parece a la anterior.
    // A 1x copia las muestras tal cual.
    public sealed class PcmTempo
    {
        readonly PcmTape tape;
        readonly int hop, overlap, seek;
        long next;      // por donde seguiria la onda sin cortes
        double ideal;   // por donde toca ir segun la velocidad
        readonly short[] tail, area;

        public PcmTempo(PcmTape tape, long start)
        {
            this.tape = tape;
            hop = tape.Rate / 25;
            overlap = tape.Rate / 100;
            seek = tape.Rate * 15 / 1000;
            tail = new short[overlap];
            area = new short[2 * seek + overlap];
            next = start;
            ideal = start;
        }

        public int Hop { get { return hop; } }
        public double Position { get { return ideal; } }

        // Escribe hasta Hop muestras y devuelve cuantas; 0 si no queda nada.
        public int Next(short[] output, double speed)
        {
            long end = tape.Length;
            int count;
            if (Math.Abs(speed - 1.0) < 0.001)
            {
                count = (int)Math.Min(hop, end - next);
                if (count <= 0) { ideal = Math.Max(ideal, end); return 0; }
                tape.Read(next, output, 0, count);
                next += count;
                ideal = next;
                return count;
            }
            if (ideal + seek + hop > end)
            {
                // El ultimo tramo sale sin estirar, para no perder el final.
                count = (int)Math.Min(hop, end - next);
                if (count <= 0) { next = end; ideal = end; return 0; }
                tape.Read(next, output, 0, count);
                next += count;
                ideal = Math.Max(ideal, Math.Min(end, next));
                return count;
            }
            long from = Best((long)Math.Round(ideal));
            tape.Read(from, output, 0, hop);
            if (from != next)
            {
                tape.Read(next, tail, 0, overlap);
                for (int i = 0; i < overlap; i++)
                    output[i] = (short)((tail[i] * (overlap - i) + output[i] * i) / overlap);
            }
            next = from + hop;
            ideal += hop * speed;
            return hop;
        }

        long Best(long center)
        {
            if (center == next) return next;
            long first = Math.Max(0, center - seek);
            int span = (int)(center + seek - first);
            tape.Read(next, tail, 0, overlap);
            tape.Read(first, area, 0, span + overlap);
            double own = 0, energy = 0;
            for (int i = 0; i < overlap; i++) { own += (double)tail[i] * tail[i]; energy += (double)area[i] * area[i]; }
            // En silencio cualquier union vale: la que toca por el ritmo.
            if (own < overlap * 100.0) return center;
            double best = double.MinValue;
            int chosen = (int)(center - first);
            for (int k = 0; k <= span; k++)
            {
                long sum = 0;
                for (int i = 0; i < overlap; i++) sum += tail[i] * area[k + i];
                double score = sum / Math.Sqrt(Math.Max(energy, 1.0));
                if (score > best) { best = score; chosen = k; }
                if (k < span)
                    energy += (double)area[k + overlap] * area[k + overlap] - (double)area[k] * area[k];
            }
            return first + chosen;
        }
    }

    // Por donde salen las muestras. En la app, waveOut; en las pruebas, un
    // dispositivo simulado, para ver que se entrega y donde se corta sin sonar.
    public interface IPcmDevice : IDisposable
    {
        int Rate { get; }
        bool HasRoom { get; }
        long Played { get; }
        void Write(short[] samples, int count);
        void Pause();
        void Restart();
        void Reset();
    }

    public sealed class PcmStream : IDisposable
    {
        const int Buffers = 5;              // 5 de 40 ms: 200 ms por delante
        const int PauseReleaseMs = 10000;   // en pausa larga suelta el dispositivo
        const int IdleReleaseMs = 3000;
        const int StallMs = 1500;
        const int RetryMs = 300, MaxRetries = 12;

        readonly SynchronizationContext ui;
        readonly Func<int, IPcmDevice> openDevice;
        readonly object gate = new object();
        readonly AutoResetEvent wake = new AutoResetEvent(false);
        Thread worker;
        bool disposed;

        // Lo que pide la interfaz.
        PcmTape tape;
        Uri source;
        int epoch;              // cambia con cada Open, Stop, Close o salto
        int opened;             // cambia solo con Open y Close
        bool wantPlay, ended;
        double startAt;
        double speed = 1.0, volume = 1.0;
        // Lo que informa el hilo de audio.
        double heard;
        int reopens;
        string lastError = "";

        public event EventHandler MediaOpened;
        public event EventHandler MediaEnded;
        public event EventHandler MediaFailed;

        public PcmStream(SynchronizationContext ui) : this(ui, null) { }
        public PcmStream(SynchronizationContext ui, Func<int, IPcmDevice> device)
        {
            this.ui = ui;
            openDevice = device ?? delegate(int rate) { return new WaveOut(rate, Buffers, wake); };
        }

        public Uri Source { get { return source; } }
        public bool Ended { get { return ended; } }
        public int Reopens { get { return reopens; } }
        public string LastError { get { return lastError; } }
        public int LoadedParts { get { PcmTape t = tape; return t == null ? 0 : t.LoadedParts; } }
        public double SpeedRatio { get { return speed; } set { lock (gate) speed = Math.Max(0.25, Math.Min(4.0, value)); } }
        public double Volume { get { return volume; } set { lock (gate) volume = Math.Max(0.0, Math.Min(1.0, value)); } }

        public TimeSpan Position
        {
            get
            {
                lock (gate)
                    return tape == null ? TimeSpan.Zero : TimeSpan.FromTicks((long)(heard / tape.Rate * TimeSpan.TicksPerSecond));
            }
            set
            {
                lock (gate)
                {
                    if (tape == null) return;
                    startAt = Math.Max(0, Math.Min(tape.Length, value.TotalSeconds * tape.Rate));
                    heard = startAt;
                    ended = false;
                    epoch++;
                }
                wake.Set();
            }
        }

        public void Open(Uri file)
        {
            PcmTape fresh = new PcmTape();
            bool ok = false;
            string error = "Formato no admitido";
            try { ok = fresh.Add(file.LocalPath) >= 0; }
            catch (Exception e) { error = e.Message; }
            int mine;
            lock (gate)
            {
                tape = ok ? fresh : null;
                source = file;
                startAt = 0; heard = 0;
                wantPlay = false; ended = false;
                epoch++;
                mine = ++opened;
                if (!ok) lastError = error;
            }
            wake.Set();
            Raise(ok ? MediaOpened : MediaFailed, mine);
        }

        // Anade una frase al final de lo que suena. Devuelve el segundo en que
        // empieza, o -1 si ya no cabe (el flujo termino o cambia el formato):
        // entonces la lectura sigue por MediaEnded y Open, como siempre.
        public double Append(string path)
        {
            double at;
            lock (gate)
            {
                if (tape == null || ended) return -1;
                try { at = tape.Add(path); } catch (Exception e) { lastError = e.Message; return -1; }
            }
            wake.Set();
            return at;
        }

        public void Play()
        {
            lock (gate)
            {
                if (tape == null || disposed) return;
                if (ended) { ended = false; startAt = 0; heard = 0; epoch++; }
                wantPlay = true;
                if (worker == null)
                {
                    worker = new Thread(Run);
                    worker.IsBackground = true;
                    worker.Priority = ThreadPriority.Highest;
                    worker.Name = "ReadAloud audio";
                    worker.Start();
                }
            }
            wake.Set();
        }

        public void Pause()
        {
            lock (gate) wantPlay = false;
            wake.Set();
        }

        public void Stop()
        {
            lock (gate) { wantPlay = false; ended = false; startAt = 0; heard = 0; epoch++; }
            wake.Set();
        }

        public void Close()
        {
            lock (gate)
            {
                wantPlay = false; ended = false; tape = null; source = null;
                startAt = 0; heard = 0; epoch++; opened++;
            }
            wake.Set();
        }

        public void Dispose()
        {
            Thread t;
            lock (gate) { disposed = true; t = worker; }
            Close();
            if (t != null && t != Thread.CurrentThread) t.Join(2000);
        }

        void Raise(EventHandler handler, int mine)
        {
            if (handler == null) return;
            SendOrPostCallback call = delegate
            {
                // Un aviso de un archivo que ya se cambio no llega.
                lock (gate) if (mine != opened) return;
                handler(this, EventArgs.Empty);
            };
            if (ui != null) ui.Post(call, null); else call(null);
        }

        // ---- hilo de audio ----
        sealed class Sent { public long End; public int Count; public double From, To; }

        void Run()
        {
            IPcmDevice device = null;
            PcmTempo tempo = null;
            PcmTape current = null;
            Queue<Sent> sent = new Queue<Sent>();
            Stopwatch quiet = Stopwatch.StartNew(), stall = Stopwatch.StartNew(), retry = Stopwatch.StartNew();
            int seen = -1, retries = 0;
            long written = 0, played = 0;
            double gain = 0, resumeAt = 0;
            bool paused = false, fresh = true;
            short[] block = null;

            while (true)
            {
                PcmTape t; bool play, end; int now, mine; double rate, level;
                lock (gate)
                {
                    if (disposed) break;
                    t = tape; play = wantPlay; now = epoch; mine = opened; rate = speed; level = volume; end = ended;
                    if (now != seen) resumeAt = startAt;
                }
                try
                {
                    if (now != seen)
                    {
                        // Otro archivo u otro punto: lo que quedaba en cola no suena.
                        // Antes de vaciar: si el dispositivo ya no esta, Reset falla
                        // y se seguiria con el archivo y la cola de antes.
                        seen = now;
                        bool queued = sent.Count > 0;
                        sent.Clear(); if (queued) written = 0; played = written;
                        current = t; tempo = null; fresh = true; retries = 0;
                        quiet.Restart(); stall.Restart();
                        // Si ya se entrego todo no se vacia: cortaria los ultimos
                        // milisegundos, que aun estan en el mezclador de Windows.
                        if (device != null && queued) { device.Reset(); paused = false; }
                    }
                    if (t == null || !play || end)
                    {
                        if (device != null)
                        {
                            if (!paused && sent.Count > 0) { device.Pause(); paused = true; }
                            if (quiet.ElapsedMilliseconds >= (t == null || end ? IdleReleaseMs : PauseReleaseMs))
                            {
                                // Al seguir se abre de nuevo en el punto exacto.
                                resumeAt = Heard(device, sent, ref played, resumeAt);
                                Publish(now, resumeAt);
                                device.Dispose(); device = null; paused = false;
                                sent.Clear(); written = 0; played = 0; tempo = null; fresh = true;
                            }
                            else if (sent.Count > 0) { resumeAt = Heard(device, sent, ref played, resumeAt); Publish(now, resumeAt); }
                        }
                        wake.WaitOne(device == null ? Timeout.Infinite : 100);
                        continue;
                    }
                    quiet.Restart();
                    if (device != null && device.Rate != t.Rate) { device.Dispose(); device = null; paused = false; }
                    if (device == null)
                    {
                        if (retries > 0 && retry.ElapsedMilliseconds < RetryMs) { wake.WaitOne(50); continue; }
                        device = openDevice(t.Rate);
                        paused = false; stall.Restart();
                    }
                    if (tempo == null)
                    {
                        tempo = new PcmTempo(current, (long)Math.Round(resumeAt));
                        block = new short[tempo.Hop];
                    }
                    if (paused) { device.Restart(); paused = false; stall.Restart(); }

                    long before = played;
                    resumeAt = Heard(device, sent, ref played, resumeAt);
                    if (played != before || sent.Count == 0) { stall.Restart(); if (played > 0) retries = 0; }
                    Publish(now, resumeAt);
                    if (stall.ElapsedMilliseconds > StallMs) throw new InvalidOperationException("El dispositivo dejo de avanzar");

                    current.Keep((long)tempo.Position);
                    bool dry = false;
                    while (!dry && device.HasRoom)
                    {
                        double from = tempo.Position;
                        int count = tempo.Next(block, rate);
                        if (count == 0) { dry = true; break; }
                        if (fresh) { gain = level; fresh = false; }
                        for (int i = 0; i < count; i++)
                        {
                            // El volumen cambia a lo largo del tramo, sin chasquido.
                            double g = gain + (level - gain) * i / count;
                            if (g < 0.9999) block[i] = (short)(block[i] * g);
                        }
                        gain = level;
                        device.Write(block, count);
                        written += count;
                        Sent s = new Sent();
                        s.End = written; s.Count = count; s.From = from; s.To = tempo.Position;
                        sent.Enqueue(s);
                    }
                    if (dry && sent.Count == 0)
                    {
                        bool done = false;
                        lock (gate)
                        {
                            // Si justo llego otra frase, sigue sin avisar.
                            if (now == epoch && tempo.Position >= t.Length)
                            {
                                ended = true; wantPlay = false; heard = t.Length; done = true;
                            }
                        }
                        if (done) { quiet.Restart(); Raise(MediaEnded, mine); }
                        continue;
                    }
                    wake.WaitOne(15);
                }
                catch (Exception e)
                {
                    // Auriculares desconectados, servicio de audio reiniciado...
                    // Se reabre donde iba; si no se puede, decide la interfaz.
                    lastError = e.Message;
                    // Hasta donde se oyo de verdad: lo que quedaba en cola no suena.
                    if (device != null && sent.Count > 0) { try { resumeAt = Heard(device, sent, ref played, resumeAt); } catch { } }
                    Publish(now, resumeAt);
                    if (device != null) { try { device.Dispose(); } catch { } device = null; }
                    sent.Clear(); written = 0; played = 0; tempo = null; fresh = true; paused = false;
                    retry.Restart();
                    reopens++;
                    if (++retries > MaxRetries || e is IOException || e is UnauthorizedAccessException)
                    {
                        retries = 0;
                        lock (gate) { if (now != epoch) continue; wantPlay = false; }
                        Raise(MediaFailed, mine);
                    }
                }
            }
            if (device != null) device.Dispose();
        }

        // Muestra de la tira que esta sonando, segun el reloj del dispositivo.
        static double Heard(IPcmDevice device, Queue<Sent> sent, ref long played, double last)
        {
            if (sent.Count == 0) return last;
            played = Math.Max(played, device.Played);
            while (sent.Count > 0 && sent.Peek().End <= played) last = sent.Dequeue().To;
            if (sent.Count == 0) return last;
            Sent s = sent.Peek();
            double part = (played - (s.End - s.Count)) / (double)s.Count;
            return part <= 0 ? s.From : s.From + (s.To - s.From) * part;
        }

        void Publish(int now, double position)
        {
            lock (gate) if (now == epoch) heard = position;
        }
    }

    // waveOut sobre el dispositivo predeterminado: Windows convierte el formato
    // y pasa el sonido al nuevo dispositivo si el predeterminado cambia.
    sealed class WaveOut : IPcmDevice
    {
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        struct Format { public ushort Tag, Channels; public int Rate, Bytes; public ushort Frame, Bits, Extra; }
        [StructLayout(LayoutKind.Sequential)]
        struct Header { public IntPtr Data; public int Length, Recorded; public IntPtr User; public int Flags, Loops; public IntPtr Next, Reserved; }
        [StructLayout(LayoutKind.Sequential)]
        struct Time { public int Kind; public uint Value; public int Pad; }

        [DllImport("winmm.dll")] static extern int waveOutOpen(out IntPtr handle, int device, ref Format format, IntPtr callback, IntPtr instance, int flags);
        [DllImport("winmm.dll")] static extern int waveOutPrepareHeader(IntPtr handle, IntPtr header, int size);
        [DllImport("winmm.dll")] static extern int waveOutUnprepareHeader(IntPtr handle, IntPtr header, int size);
        [DllImport("winmm.dll")] static extern int waveOutWrite(IntPtr handle, IntPtr header, int size);
        [DllImport("winmm.dll")] static extern int waveOutReset(IntPtr handle);
        [DllImport("winmm.dll")] static extern int waveOutPause(IntPtr handle);
        [DllImport("winmm.dll")] static extern int waveOutRestart(IntPtr handle);
        [DllImport("winmm.dll")] static extern int waveOutClose(IntPtr handle);
        [DllImport("winmm.dll")] static extern int waveOutGetPosition(IntPtr handle, ref Time time, int size);

        static readonly int HeaderSize = Marshal.SizeOf(typeof(Header));
        static readonly int FlagsAt = (int)Marshal.OffsetOf(typeof(Header), "Flags");
        static readonly int LengthAt = (int)Marshal.OffsetOf(typeof(Header), "Length");
        readonly IntPtr[] headers;
        readonly int capacity;
        IntPtr handle;
        public int Rate { get; private set; }

        public WaveOut(int rate, int buffers, AutoResetEvent wake)
        {
            Rate = rate;
            capacity = rate / 25 * 2;
            Format f = new Format();
            f.Tag = 1; f.Channels = 1; f.Rate = rate; f.Bytes = rate * 2; f.Frame = 2; f.Bits = 16;
            // CALLBACK_EVENT: despierta al hilo cuando termina cada tramo.
            Check(waveOutOpen(out handle, -1, ref f, wake.SafeWaitHandle.DangerousGetHandle(), IntPtr.Zero, 0x50000));
            headers = new IntPtr[buffers];
            try
            {
                for (int i = 0; i < buffers; i++)
                {
                    IntPtr h = Marshal.AllocHGlobal(HeaderSize + capacity);
                    Header zero = new Header();
                    zero.Data = IntPtr.Add(h, HeaderSize);
                    zero.Length = capacity;
                    Marshal.StructureToPtr(zero, h, false);
                    headers[i] = h;
                    Check(waveOutPrepareHeader(handle, h, HeaderSize));
                }
            }
            catch { Dispose(); throw; }
        }

        static void Check(int code)
        {
            if (code != 0) throw new InvalidOperationException("waveOut " + code);
        }

        // Libre: sin la marca WHDR_INQUEUE.
        int Free()
        {
            for (int i = 0; i < headers.Length; i++)
                if ((Marshal.ReadInt32(headers[i], FlagsAt) & 0x10) == 0) return i;
            return -1;
        }

        public bool HasRoom { get { return Free() >= 0; } }

        public void Write(short[] samples, int count)
        {
            IntPtr h = headers[Free()];
            Marshal.Copy(samples, 0, Marshal.ReadIntPtr(h), count);
            Marshal.WriteInt32(h, LengthAt, count * 2);
            Check(waveOutWrite(handle, h, HeaderSize));
        }

        // Muestras oidas desde que se abrio o se vacio.
        public long Played
        {
            get
            {
                Time t = new Time();
                t.Kind = 2;
                Check(waveOutGetPosition(handle, ref t, Marshal.SizeOf(typeof(Time))));
                return t.Kind == 2 ? t.Value : t.Value / 2;
            }
        }

        public void Pause() { Check(waveOutPause(handle)); }
        public void Restart() { Check(waveOutRestart(handle)); }
        public void Reset() { Check(waveOutReset(handle)); }

        public void Dispose()
        {
            if (handle == IntPtr.Zero) return;
            waveOutReset(handle);
            foreach (IntPtr h in headers ?? new IntPtr[0])
            {
                if (h == IntPtr.Zero) continue;
                waveOutUnprepareHeader(handle, h, HeaderSize);
                Marshal.FreeHGlobal(h);
            }
            waveOutClose(handle);
            handle = IntPtr.Zero;
        }
    }
}
