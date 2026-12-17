// La voz Kokoro en el procesador, con lo que ya trae Piper: onnxruntime.dll
// (el modelo) y espeak-ng.dll (la pronunciacion). Sin Python ni programas
// aparte: lib\servidor_kokoro.ps1 lo compila al abrir con Add-Type.
// C# 5 y solo ASCII: lo compila tambien Windows PowerShell 5.1.

using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

namespace ReadAloud
{
    public sealed class Kokoro : IDisposable
    {
        public const int SampleRate = 24000;
        const int StyleSize = 256, StyleRows = 510, MaxTokens = 509;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr LoadLibraryEx(string path, IntPtr file, uint flags);
        [DllImport("kernel32.dll", CharSet = CharSet.Ansi, SetLastError = true)]
        static extern IntPtr GetProcAddress(IntPtr module, string name);

        // ---- espeak-ng ----
        delegate int EspeakInitialize(int output, int buflength, IntPtr path, int options);
        delegate int EspeakSetVoice(IntPtr name);
        delegate IntPtr EspeakPhonemes(ref IntPtr text, int textMode, int phonemeMode);
        EspeakSetVoice setVoice;
        EspeakPhonemes toPhonemes;
        string voiceSet = "";

        // ---- ONNX Runtime: la tabla de funciones de OrtApi, por posicion.
        // Solo crece por el final, asi que vale de la 1.14 en adelante. ----
        delegate IntPtr GetApiBase();
        delegate IntPtr GetApi(uint version);
        delegate IntPtr Get1(out IntPtr value);
        delegate IntPtr CreateEnv(int level, IntPtr id, out IntPtr env);
        delegate IntPtr CreateSession(IntPtr env, [MarshalAs(UnmanagedType.LPWStr)] string path, IntPtr options, out IntPtr session);
        delegate IntPtr RunSession(IntPtr session, IntPtr runOptions, IntPtr[] inputNames, IntPtr[] inputs, UIntPtr inputCount, IntPtr[] outputNames, UIntPtr outputCount, IntPtr[] outputs);
        delegate IntPtr SetInt(IntPtr options, int value);
        delegate IntPtr CreateCpuMemoryInfo(int allocator, int memType, out IntPtr info);
        delegate IntPtr CreateTensor(IntPtr info, IntPtr data, UIntPtr bytes, long[] shape, UIntPtr rank, int type, out IntPtr value);
        delegate IntPtr GetData(IntPtr value, out IntPtr data);
        delegate IntPtr GetShape(IntPtr value, out IntPtr info);
        delegate IntPtr GetCount(IntPtr info, out UIntPtr count);
        delegate IntPtr GetMessage(IntPtr status);
        delegate void Release(IntPtr value);

        IntPtr api, env, session, memory;
        readonly Dictionary<string, long> tokens = new Dictionary<string, long>(StringComparer.Ordinal);
        readonly Dictionary<int, float[]> styles = new Dictionary<int, float[]>();
        readonly string folder;
        readonly IntPtr[] inputNames, outputNames;

        T Api<T>(int index) where T : class
        {
            return (T)(object)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(api, index * IntPtr.Size), typeof(T));
        }

        static T Export<T>(IntPtr module, string name) where T : class
        {
            IntPtr p = GetProcAddress(module, name);
            if (p == IntPtr.Zero) throw new EntryPointNotFoundException(name);
            return (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T));
        }

        static IntPtr Load(string path)
        {
            // LOAD_WITH_ALTERED_SEARCH_PATH: sus dependencias, de su carpeta. La
            // ruta entera evita la onnxruntime.dll de Windows, que es otra.
            IntPtr m = LoadLibraryEx(path, IntPtr.Zero, 8);
            if (m == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error(), Path.GetFileName(path));
            return m;
        }

        static IntPtr Utf8(string s)
        {
            byte[] b = Encoding.UTF8.GetBytes(s);
            IntPtr p = Marshal.AllocHGlobal(b.Length + 1);
            Marshal.Copy(b, 0, p, b.Length);
            Marshal.WriteByte(p, b.Length, 0);
            return p;
        }

        static string FromUtf8(IntPtr p)
        {
            if (p == IntPtr.Zero) return "";
            int n = 0;
            while (Marshal.ReadByte(p, n) != 0) n++;
            byte[] b = new byte[n];
            Marshal.Copy(p, b, 0, n);
            return Encoding.UTF8.GetString(b);
        }

        void Check(IntPtr status)
        {
            if (status == IntPtr.Zero) return;
            string text = FromUtf8(Api<GetMessage>(2)(status));
            Api<Release>(93)(status);
            throw new InvalidOperationException("onnxruntime: " + text);
        }

        // piperDir es tambien la carpeta actual del proceso: espeak-ng lee las
        // rutas en la pagina de codigos de Windows, y con "." no importa como
        // se llame la carpeta del usuario.
        public Kokoro(string piperDir, string modelDir, int voice, int threads)
        {
            IntPtr esp = Load(Path.Combine(piperDir, "espeak-ng.dll"));
            IntPtr dot = Utf8(".");
            if (Export<EspeakInitialize>(esp, "espeak_Initialize")(2, 0, dot, 0) <= 0) throw new InvalidOperationException("espeak-ng no encontro sus datos.");
            Marshal.FreeHGlobal(dot);
            setVoice = Export<EspeakSetVoice>(esp, "espeak_SetVoiceByName");
            toPhonemes = Export<EspeakPhonemes>(esp, "espeak_TextToPhonemes");

            foreach (string line in File.ReadAllLines(Path.Combine(modelDir, "tokens.txt"), Encoding.UTF8))
            {
                int cut = line.LastIndexOf(' ');
                if (cut < 0) continue;
                tokens[cut == 0 ? " " : line.Substring(0, cut)] = long.Parse(line.Substring(cut + 1));
            }
            folder = modelDir;
            Style(voice);

            IntPtr ort = Load(Path.Combine(piperDir, "onnxruntime.dll"));
            IntPtr b = Export<GetApiBase>(ort, "OrtGetApiBase")();
            GetApi getApi = (GetApi)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(b), typeof(GetApi));
            api = getApi(14);
            if (api == IntPtr.Zero) throw new InvalidOperationException("onnxruntime.dll es demasiado antigua.");
            IntPtr id = Utf8("read_aloud");
            Check(Api<CreateEnv>(3)(3, id, out env));
            IntPtr options;
            Check(Api<Get1>(10)(out options));
            Check(Api<SetInt>(24)(options, threads));
            Check(Api<SetInt>(25)(options, 1));
            Check(Api<CreateSession>(7)(env, Path.Combine(modelDir, "model.onnx"), options, out session));
            Api<Release>(100)(options);
            Check(Api<CreateCpuMemoryInfo>(69)(1, 0, out memory));
            inputNames = new[] { Utf8("tokens"), Utf8("style"), Utf8("speed") };
            outputNames = new[] { Utf8("audio") };
        }

        // voices.bin: las voces una tras otra, cada una con su estilo segun el
        // largo de la frase.
        float[] Style(int voice)
        {
            float[] style;
            if (styles.TryGetValue(voice, out style)) return style;
            int size = StyleRows * StyleSize * 4, got = 0;
            byte[] raw = new byte[size];
            using (FileStream f = File.OpenRead(Path.Combine(folder, "voices.bin")))
            {
                if (voice < 0 || f.Length < (long)size * (voice + 1)) throw new InvalidDataException("voices.bin no tiene la voz " + voice);
                f.Position = (long)size * voice;
                while (got < size)
                {
                    int n = f.Read(raw, got, size - got);
                    if (n <= 0) throw new EndOfStreamException("voices.bin");
                    got += n;
                }
            }
            style = new float[size / 4];
            Buffer.BlockCopy(raw, 0, style, 0, size);
            styles[voice] = style;
            return style;
        }

        // ---- Texto a fonemas, como los que uso el modelo al entrenar (misaki) ----
        string Espeak(string text, string lang)
        {
            if (lang != voiceSet)
            {
                IntPtr n = Utf8(lang);
                int r = setVoice(n);
                Marshal.FreeHGlobal(n);
                if (r != 0) throw new InvalidOperationException("espeak-ng no tiene la voz " + lang);
                voiceSet = lang;
            }
            IntPtr buffer = Utf8(text), at = buffer;
            StringBuilder sb = new StringBuilder();
            while (at != IntPtr.Zero)
            {
                // Texto en UTF-8; IPA, con ^ entre las letras de un mismo sonido.
                string p = FromUtf8(toPhonemes(ref at, 1, 0x02 | 0x80 | ('^' << 8))).Trim();
                if (p.Length == 0) continue;
                if (sb.Length > 0) sb.Append(' ');
                sb.Append(p);
            }
            Marshal.FreeHGlobal(buffer);
            return Regex.Replace(sb.ToString(), @"\(.*?\)", "");
        }

        static readonly string[,] Common = {
            { "a^\u026A", "I" }, { "a^\u028A", "W" }, { "d^z", "\u02A3" }, { "d^\u0292", "\u02A4" }, { "e^\u026A", "A" }, { "o^\u028A", "O" },
            { "\u0259^\u028A", "Q" }, { "s^s", "S" }, { "t^s", "\u02A6" }, { "t^\u0283", "\u02A7" }, { "\u0254^\u026A", "Y" }, { "-", "" } };
        static readonly string[,] English = {
            { "\u0294\u02CCn\u0329", "\u0294n" }, { "\u0294n\u0329", "\u0294n" }, { "a^\u026A", "I" }, { "a^\u028A", "W" }, { "d^\u0292", "\u02A4" },
            { "e^\u026A", "A" }, { "t^\u0283", "\u02A7" }, { "\u0254^\u026A", "Y" }, { "\u0259^l", "\u1D4Al" }, { "\u02B2o", "jo" }, { "\u02B2\u0259", "j\u0259" },
            { "e", "A" }, { "\u02B2", "" }, { "\u025A", "\u0259\u0279" }, { "r", "\u0279" }, { "x", "k" }, { "\u00E7", "k" }, { "\u0250", "\u0259" }, { "\u026C", "l" }, { "\u0303", "" } };
        static readonly string[,] EnglishEnd = {
            { "o^\u028A", "O" }, { "\u025C\u02D0\u0279", "\u025C\u0279" }, { "\u025C\u02D0", "\u025C\u0279" }, { "\u026A\u0259", "i\u0259" }, { "\u02D0", "" },
            { "o", "\u0254" }, { "\u027E", "T" }, { "\u0294", "t" } };
        const string Marks = ";:,.!?\u00A1\u00BF\u2014\u2026\"\u201C\u201D()";

        static string Apply(string p, string[,] table)
        {
            for (int i = 0; i < table.GetLength(0); i++) p = p.Replace(table[i, 0], table[i, 1]);
            return p;
        }

        // La puntuacion se conserva: el modelo la usa para entonar.
        public string Phonemes(string text, string lang)
        {
            StringBuilder sb = new StringBuilder();
            foreach (string part in Regex.Split(text, "([" + Regex.Escape(Marks) + "]+)"))
            {
                if (part.Length == 0) continue;
                if (part.Trim().Length == 0) { sb.Append(' '); continue; }
                if (Marks.IndexOf(part[0]) >= 0) { sb.Append(part); continue; }
                string p = Espeak(part.Trim(), lang);
                if (lang.StartsWith("en", StringComparison.Ordinal))
                {
                    p = Apply(p, English);
                    p = Regex.Replace(p, "(\\S)\u0329", "\u1D4A$1");
                    p = Apply(p, EnglishEnd);
                }
                else p = Apply(p, Common);
                if (char.IsWhiteSpace(part[0])) sb.Append(' ');
                sb.Append(p.Replace("^", ""));
                if (char.IsWhiteSpace(part[part.Length - 1])) sb.Append(' ');
            }
            return Regex.Replace(sb.ToString(), " +", " ").Trim();
        }

        public long[] Tokens(string phonemes)
        {
            List<long> ids = new List<long>();
            foreach (char c in phonemes)
            {
                long id;
                if (tokens.TryGetValue(c.ToString(), out id)) ids.Add(id);
            }
            return ids.ToArray();
        }

        float[] Run(long[] ids, float[] style, float speed)
        {
            long[] input = new long[ids.Length + 2];
            Array.Copy(ids, 0, input, 1, ids.Length);
            float[] row = new float[StyleSize];
            Array.Copy(style, Math.Min(ids.Length, StyleRows - 1) * StyleSize, row, 0, StyleSize);
            float[] rate = { speed };
            GCHandle a = GCHandle.Alloc(input, GCHandleType.Pinned), b = GCHandle.Alloc(row, GCHandleType.Pinned), c = GCHandle.Alloc(rate, GCHandleType.Pinned);
            IntPtr[] values = new IntPtr[3], outputs = new IntPtr[1];
            IntPtr info = IntPtr.Zero;
            try
            {
                CreateTensor create = Api<CreateTensor>(49);
                Check(create(memory, a.AddrOfPinnedObject(), (UIntPtr)(ulong)(input.Length * 8), new long[] { 1, input.Length }, (UIntPtr)2, 7, out values[0]));
                Check(create(memory, b.AddrOfPinnedObject(), (UIntPtr)(ulong)(StyleSize * 4), new long[] { 1, StyleSize }, (UIntPtr)2, 1, out values[1]));
                Check(create(memory, c.AddrOfPinnedObject(), (UIntPtr)4, new long[] { 1 }, (UIntPtr)1, 1, out values[2]));
                Check(Api<RunSession>(9)(session, IntPtr.Zero, inputNames, values, (UIntPtr)3, outputNames, (UIntPtr)1, outputs));
                IntPtr data;
                UIntPtr count;
                Check(Api<GetData>(51)(outputs[0], out data));
                Check(Api<GetShape>(65)(outputs[0], out info));
                Check(Api<GetCount>(64)(info, out count));
                float[] wave = new float[(int)(ulong)count];
                Marshal.Copy(data, wave, 0, wave.Length);
                return wave;
            }
            finally
            {
                if (info != IntPtr.Zero) Api<Release>(99)(info);
                foreach (IntPtr v in values) if (v != IntPtr.Zero) Api<Release>(96)(v);
                if (outputs[0] != IntPtr.Zero) Api<Release>(96)(outputs[0]);
                a.Free(); b.Free(); c.Free();
            }
        }

        // El modelo admite 509 sonidos: lo mas largo se parte en la ultima coma
        // o espacio que quepa.
        public float[] Say(string text, int voice, string lang, float speed)
        {
            float[] style = Style(voice);
            string p = Phonemes(text, lang);
            List<float> all = new List<float>();
            while (p.Length > 0)
            {
                string piece = p;
                if (p.Length > MaxTokens)
                {
                    int cut = p.LastIndexOfAny(new[] { ',', ';', ':', '.' }, MaxTokens - 1, MaxTokens / 2);
                    if (cut < 0) cut = p.LastIndexOf(' ', MaxTokens - 1);
                    if (cut <= 0) cut = MaxTokens - 1;
                    piece = p.Substring(0, cut + 1);
                }
                p = p.Substring(piece.Length).TrimStart();
                long[] ids = Tokens(piece);
                if (ids.Length > 0) all.AddRange(Run(ids, style, speed));
            }
            return all.ToArray();
        }

        // Quita el silencio de los bordes (deja edge segundos) y agrega el del
        // final, como Piper. gain: el volumen, siempre el mismo. WAV de 16 bits, mono.
        public static double Save(string path, float[] wave, double edge, double tail, double gain)
        {
            int first = 0, last = wave.Length - 1, keep = (int)(edge * SampleRate);
            while (first < wave.Length && Math.Abs(wave[first]) < 0.01f) first++;
            while (last > first && Math.Abs(wave[last]) < 0.01f) last--;
            first = Math.Max(0, first - keep);
            last = Math.Min(wave.Length - 1, last + keep * 2);
            int n = Math.Max(0, last - first + 1), silence = (int)(tail * SampleRate);
            byte[] data = new byte[(n + silence) * 2];
            for (int i = 0; i < n; i++)
            {
                double y = wave[first + i] * gain, a = Math.Abs(y);
                // Los picos se doblan con suavidad en vez de cortarse.
                if (a > 0.8) y = Math.Sign(y) * (0.8 + 0.2 * Math.Tanh((a - 0.8) / 0.2));
                short v = (short)Math.Round(y * 32767.0);
                data[2 * i] = (byte)v;
                data[2 * i + 1] = (byte)(v >> 8);
            }
            using (BinaryWriter w = new BinaryWriter(File.Create(path)))
            {
                w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + data.Length); w.Write(Encoding.ASCII.GetBytes("WAVEfmt "));
                w.Write(16); w.Write((short)1); w.Write((short)1); w.Write(SampleRate); w.Write(SampleRate * 2); w.Write((short)2); w.Write((short)16);
                w.Write(Encoding.ASCII.GetBytes("data")); w.Write(data.Length); w.Write(data);
            }
            return (n + silence) / (double)SampleRate;
        }

        public void Dispose()
        {
            if (session != IntPtr.Zero) { Api<Release>(95)(session); session = IntPtr.Zero; }
            if (memory != IntPtr.Zero) { Api<Release>(94)(memory); memory = IntPtr.Zero; }
            if (env != IntPtr.Zero) { Api<Release>(92)(env); env = IntPtr.Zero; }
        }
    }
}
