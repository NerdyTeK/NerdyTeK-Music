// NerdyTeK Music: full screen visuals. Compiled by the app at start (Add-Type), so nothing extra to install.
//   Audio  hears what the PC is playing (Windows "loopback" capture, the same thing a screen recorder uses
//          for sound) and turns it into bands, low notes to high. Read-only: it never changes the sound.
//          It listens to whichever speakers/headphones the music is actually coming out of, and moves to
//          another one by itself when the sound moves there. If a player hides its sound from capture, the
//          bars follow the volume meter instead; if even that fails, a calm motion.
//   Viz    draws everything that moves every frame on its own (bars and their caps, the wave, the ring, the
//          floating light, the glow, the cover's beat, the background's breathing, the progress line), so the
//          PowerShell side does no work per frame and the motion stays smooth. Every look is a setting.
//          Nothing is blurred per frame: the background is a small pre-blurred copy of the cover, and the
//          glow is a soft shape that only changes size and strength.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace NtStage {
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    class MMDeviceEnumeratorCo { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IMMDeviceCollection devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice endpoint);
    }

    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceCollection {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int Item(uint index, out IMMDevice device);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice {
        [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
        [PreserveSig] int OpenPropertyStore(int access, out IntPtr store);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out int state);
    }

    [ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioMeterInformation {
        [PreserveSig] int GetPeakValue(out float peak);
    }

    [ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioClient {
        [PreserveSig] int Initialize(int shareMode, int streamFlags, long bufferDuration, long periodicity, IntPtr format, IntPtr sessionGuid);
        [PreserveSig] int GetBufferSize(out uint frames);
        [PreserveSig] int GetStreamLatency(out long latency);
        [PreserveSig] int GetCurrentPadding(out uint padding);
        [PreserveSig] int IsFormatSupported(int shareMode, IntPtr format, out IntPtr closest);
        [PreserveSig] int GetMixFormat(out IntPtr format);
        [PreserveSig] int GetDevicePeriod(out long defaultPeriod, out long minimumPeriod);
        [PreserveSig] int Start();
        [PreserveSig] int Stop();
        [PreserveSig] int Reset();
        [PreserveSig] int SetEventHandle(IntPtr handle);
        [PreserveSig] int GetService(ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object service);
    }

    [ComImport, Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioCaptureClient {
        [PreserveSig] int GetBuffer(out IntPtr data, out uint frames, out uint flags, out ulong devicePosition, out ulong qpcPosition);
        [PreserveSig] int ReleaseBuffer(uint frames);
        [PreserveSig] int GetNextPacketSize(out uint frames);
    }

    public static class Audio {
        public const int N = 2048;                       // samples per look: about 43 ms at 48 kHz
        static readonly float[] ring = new float[N];
        static int head = 0;
        static readonly object gate = new object();
        static volatile float peak = 0f;                 // the volume meter of the speakers being listened to
        static volatile float heard = 0f;                // the loudest sample the capture read in the last second
        static volatile int gen = 0;
        static volatile bool run = false;
        static string lastId = null;                     // the speakers the music was on last time
        static int rate = 48000;
        public static volatile string Mode = "off";      // loopback, meter, none, off
        public static volatile string Error = "";
        public static volatile string Info = "";
        public static float Peak { get { return peak; } }
        public static float Heard { get { return heard; } }
        public static int Rate { get { return rate; } }

        public static void Start() {
            if (run) return;
            run = true;
            int my = ++gen;
            var t = new Thread(() => Loop(my));
            t.IsBackground = true;
            t.Name = "NtStageAudio";
            t.SetApartmentState(ApartmentState.MTA);
            t.Start();
        }
        public static void Stop() { run = false; gen++; }

        static void Check(int hr, string what) { if (hr != 0) throw new Exception(what + " failed (0x" + hr.ToString("X8") + ")"); }

        class Dev { public IMMDevice D; public IAudioMeterInformation M; public string Id; }

        // what one capture needs
        class Cap {
            public IAudioClient Client; public IAudioCaptureClient Reader;
            public int Channels = 2; public bool IsFloat = true; public int Index = -1;
        }

        static Cap Open(Dev d, int index) {
            object o;
            Guid iidClient = typeof(IAudioClient).GUID;
            Check(d.D.Activate(ref iidClient, 23, IntPtr.Zero, out o), "opening the sound");
            var c = new Cap();
            c.Client = (IAudioClient)o;
            c.Index = index;
            IntPtr fmt;
            Check(c.Client.GetMixFormat(out fmt), "reading the sound format");
            try {
                int tag = Marshal.ReadInt16(fmt, 0) & 0xFFFF;
                c.Channels = Math.Max(1, (int)Marshal.ReadInt16(fmt, 2));
                rate = Math.Max(8000, Marshal.ReadInt32(fmt, 4));
                int bits = Marshal.ReadInt16(fmt, 14);
                if (tag == 0xFFFE) c.IsFloat = Marshal.ReadInt32(fmt, 24) == 3;   // WAVE_FORMAT_EXTENSIBLE: the SubFormat says
                else c.IsFloat = tag == 3;
                if (!c.IsFloat && bits != 16) throw new Exception("a " + bits + "-bit sound format I cannot read");
                Check(c.Client.Initialize(0, 0x00020000, 2000000, 0, fmt, IntPtr.Zero), "listening to the sound");   // shared, loopback, 200 ms
            } finally { Marshal.FreeCoTaskMem(fmt); }
            Guid iidCap = typeof(IAudioCaptureClient).GUID;
            Check(c.Client.GetService(ref iidCap, out o), "the sound reader");
            c.Reader = (IAudioCaptureClient)o;
            Check(c.Client.Start(), "starting");
            return c;
        }

        static void Close(Cap c) { if (c != null && c.Client != null) { try { c.Client.Stop(); } catch { } } }

        static List<Dev> Devices(IMMDeviceEnumerator en) {
            var list = new List<Dev>();
            IMMDeviceCollection col;
            if (en.EnumAudioEndpoints(0, 1, out col) != 0 || col == null) return list;   // render, active
            uint n;
            if (col.GetCount(out n) != 0) return list;
            for (uint i = 0; i < n; i++) {
                IMMDevice d;
                if (col.Item(i, out d) != 0 || d == null) continue;
                var x = new Dev(); x.D = d;
                string id; if (d.GetId(out id) == 0) x.Id = id;
                object o; Guid iidMeter = typeof(IAudioMeterInformation).GUID;
                if (d.Activate(ref iidMeter, 23, IntPtr.Zero, out o) == 0) x.M = (IAudioMeterInformation)o;
                list.Add(x);
            }
            return list;
        }

        static float MeterOf(Dev d) {
            if (d == null || d.M == null) return 0f;
            float p; return d.M.GetPeakValue(out p) == 0 ? p : 0f;
        }

        static void Loop(int my) {
            Cap cap = null;
            List<Dev> devs = new List<Dev>();
            float[] fbuf = new float[0];
            short[] sbuf = new short[0];
            long frames = 0;
            var tick = Stopwatch.StartNew();
            long lastCheck = 0, lastScan = 0, quietSince = 0;
            float heardNow = 0f;
            try {
                var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCo();
                devs = Devices(en);
                // start with the default speakers (the "console" role is the one Windows plays music on)
                int cur = 0;
                IMMDevice def;
                if (en.GetDefaultAudioEndpoint(0, 0, out def) == 0 && def != null) {
                    string did; def.GetId(out did);
                    for (int i = 0; i < devs.Count; i++) if (devs[i].Id == did) cur = i;
                }
                if (devs.Count == 0) throw new Exception("no speakers or headphones found");
                // (1.8.7) start on the speakers that are playing right now (or the ones the music was on last
                // time), not always the Windows default: waiting to notice the default was silent cost 2-3 seconds
                {
                    int bestS = -1; float bestPS = 0.02f;
                    for (int i = 0; i < devs.Count; i++) { float p0 = MeterOf(devs[i]); if (p0 > bestPS) { bestPS = p0; bestS = i; } }
                    if (bestS >= 0) cur = bestS;
                    else if (lastId != null) { for (int i = 0; i < devs.Count; i++) if (devs[i].Id == lastId) cur = i; }
                }
                try { cap = Open(devs[cur], cur); Mode = "loopback"; lastId = devs[cur].Id; }
                catch (Exception e) { Error = e.Message; cap = null; Mode = devs[cur].M != null ? "meter" : "none"; }

                while (run && my == gen) {
                    if (cap != null) {
                        uint packet;
                        int guard = 0;
                        while (cap.Reader.GetNextPacketSize(out packet) == 0 && packet > 0 && guard++ < 64) {
                            IntPtr data; uint got, flags; ulong p1, p2;
                            if (cap.Reader.GetBuffer(out data, out got, out flags, out p1, out p2) != 0) break;
                            int ch = cap.Channels;
                            int n = (int)got * ch;
                            bool silent = (flags & 2) != 0;
                            if (!silent && n > 0) {
                                if (cap.IsFloat) { if (fbuf.Length < n) fbuf = new float[n]; Marshal.Copy(data, fbuf, 0, n); }
                                else { if (sbuf.Length < n) sbuf = new short[n]; Marshal.Copy(data, sbuf, 0, n); }
                            }
                            lock (gate) {
                                for (int i = 0; i < (int)got; i++) {
                                    float s = 0f;
                                    if (!silent) {
                                        for (int c = 0; c < ch; c++) s += cap.IsFloat ? fbuf[i * ch + c] : sbuf[i * ch + c] / 32768f;
                                        s /= ch;
                                    }
                                    ring[head] = s;
                                    head = (head + 1) % N;
                                    float a = Math.Abs(s); if (a > heardNow) heardNow = a;
                                }
                            }
                            frames += got;
                            cap.Reader.ReleaseBuffer(got);
                        }
                    }
                    Dev mine = (cap != null && cap.Index >= 0 && cap.Index < devs.Count) ? devs[cap.Index] : (devs.Count > 0 ? devs[0] : null);
                    peak = MeterOf(mine);

                    long ms = tick.ElapsedMilliseconds;
                    if (ms - lastCheck >= 1000) {
                        lastCheck = ms;
                        heard = heardNow; heardNow = 0f;
                        if (heard > 0.002f || peak > 0.01f) quietSince = ms;
                        // the music may be coming out of other speakers or headphones: find the loud ones
                        if (ms - quietSince > 900) {
                            if (ms - lastScan > 10000) { lastScan = ms; try { devs = Devices(new MMDeviceEnumerator2().Get()); } catch { } }
                            int best = -1; float bestP = 0.02f;
                            for (int i = 0; i < devs.Count; i++) { float p = MeterOf(devs[i]); if (p > bestP) { bestP = p; best = i; } }
                            int curIdx = cap != null ? cap.Index : -1;
                            if (best >= 0 && best != curIdx) {
                                Close(cap); cap = null;
                                try { cap = Open(devs[best], best); Mode = "loopback"; Error = ""; quietSince = ms; lastId = devs[best].Id; }
                                catch (Exception e) { Error = e.Message; Mode = "meter"; }
                            }
                        }
                        var sb = new System.Text.StringBuilder();
                        for (int i = 0; i < devs.Count; i++) sb.Append(i == 0 ? "" : " ").Append(MeterOf(devs[i]).ToString("0.000"));
                        Info = "listening to output " + ((cap != null ? cap.Index : -1) + 1) + " of " + devs.Count +
                               ", " + frames + " samples read, loudest last second " + heard.ToString("0.000") +
                               ", meters [" + sb.ToString() + "]";
                    }
                    Thread.Sleep(10);
                }
            } catch (Exception e) {
                Error = e.Message;
                if (my == gen) Mode = "none";
            } finally {
                Close(cap);
                if (my == gen) Mode = "off";
            }
        }

        // a fresh enumerator for a re-scan (COM objects are cheap to make)
        class MMDeviceEnumerator2 { public IMMDeviceEnumerator Get() { return (IMMDeviceEnumerator)new MMDeviceEnumeratorCo(); } }

        static readonly float[] re = new float[N];
        static readonly float[] im = new float[N];
        static readonly float[] hann = MakeHann();
        static float[] MakeHann() {
            var w = new float[N];
            for (int i = 0; i < N; i++) w[i] = (float)(0.5 - 0.5 * Math.Cos(2 * Math.PI * i / (N - 1)));
            return w;
        }

        // fills outp with 0..1 per band, low notes first. false when there is no real sound to read (then
        // the drawing follows the volume meter instead).
        public static bool Bands(float[] outp) { return Bands(outp, outp.Length); }
        public static bool Bands(float[] outp, int bandsN) {
            if (Mode != "loopback") return false;
            if (heard < 0.0005f && peak > 0.01f) return false;     // the player hides its sound from capture
            lock (gate) {
                for (int i = 0; i < N; i++) { re[i] = ring[(head + i) % N] * hann[i]; im[i] = 0f; }
            }
            Fft(re, im);
            bandsN = Math.Max(1, Math.Min(bandsN, outp.Length));
            double lo = 35.0, hi = Math.Min(16000.0, rate / 2.0 - 100);
            for (int b = 0; b < bandsN; b++) {
                double f0 = lo * Math.Pow(hi / lo, (double)b / bandsN);
                double f1 = lo * Math.Pow(hi / lo, (double)(b + 1) / bandsN);
                int k0 = Math.Max(1, (int)(f0 * N / rate));
                int k1 = Math.Max(k0 + 1, (int)(f1 * N / rate));
                double m = 0;
                for (int k = k0; k < k1 && k < N / 2; k++) {
                    double v = Math.Sqrt(re[k] * re[k] + im[k] * im[k]);
                    if (v > m) m = v;
                }
                double amp = m / (N / 4.0);
                double db = 20 * Math.Log10(amp + 1e-9);
                double mid = Math.Sqrt(f0 * f1);
                db += 2.0 * Math.Log(mid / 500.0, 2);           // high notes are quieter: tilt them up a little
                double val = (db + 58) / 48;
                outp[b] = (float)Math.Max(0, Math.Min(1, val));
            }
            return true;
        }

        static void Fft(float[] xr, float[] xi) {
            int n = xr.Length;
            for (int i = 1, j = 0; i < n; i++) {
                int bit = n >> 1;
                for (; (j & bit) != 0; bit >>= 1) j ^= bit;
                j ^= bit;
                if (i < j) { float t = xr[i]; xr[i] = xr[j]; xr[j] = t; t = xi[i]; xi[i] = xi[j]; xi[j] = t; }
            }
            for (int len = 2; len <= n; len <<= 1) {
                double ang = -2 * Math.PI / len;
                float wr = (float)Math.Cos(ang), wi = (float)Math.Sin(ang);
                for (int i = 0; i < n; i += len) {
                    float cr = 1f, ci = 0f;
                    for (int k = 0; k < len / 2; k++) {
                        int a = i + k, b2 = i + k + len / 2;
                        float ur = xr[a], ui = xi[a];
                        float vr = xr[b2] * cr - xi[b2] * ci, vi = xr[b2] * ci + xi[b2] * cr;
                        xr[a] = ur + vr; xi[a] = ui + vi;
                        xr[b2] = ur - vr; xi[b2] = ui - vi;
                        float ncr = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = ncr;
                    }
                }
            }
        }
    }

    // (1.9.6) one surface that many small things are drawn on in a single go. The bars, their caps and the floating light
    // used to be more than 300 separate elements, each laid out, colored and sent to the graphics card on its own,
    // every frame: that was most of what the full screen cost.
    class Sheet : FrameworkElement {
        readonly DrawingVisual v = new DrawingVisual();
        public Sheet() { IsHitTestVisible = false; AddVisualChild(v); }
        protected override int VisualChildrenCount { get { return 1; } }
        protected override Visual GetVisualChild(int index) { return v; }
        public DrawingContext Open() { return v.RenderOpen(); }
    }

    // (1.9.6) the beat the visuals are drawn on: an even 30 a second. WPF's own timers can only wait in steps of about
    // 16 ms, which makes 30 a second come out as an uneven 23. Never asks for a frame while the last one is still waiting.
    class Beat {
        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr CreateWaitableTimerEx(IntPtr sec, IntPtr name, uint flags, uint access);
        [DllImport("kernel32.dll")] static extern bool SetWaitableTimer(IntPtr h, ref long due, int period, IntPtr done, IntPtr arg, bool resume);
        [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
        volatile bool run = true;
        int waiting = 0;
        public Beat(System.Windows.Threading.Dispatcher ui, double perSecond, Action frame) {
            Action go = delegate { Interlocked.Exchange(ref waiting, 0); if (run) frame(); };
            var th = new Thread(delegate() {
                IntPtr h = CreateWaitableTimerEx(IntPtr.Zero, IntPtr.Zero, 2, 0x1F0003);     // the precise kind (Windows 10 1803 and up)
                if (h == IntPtr.Zero) h = CreateWaitableTimerEx(IntPtr.Zero, IntPtr.Zero, 0, 0x1F0003);
                var sw = Stopwatch.StartNew();
                double step = 1000.0 / perSecond, next = step;
                try {
                    while (run && !ui.HasShutdownStarted) {
                        double left = next - sw.Elapsed.TotalMilliseconds;
                        if (left > 0.5) {
                            long due = -(long)(left * 10000);
                            if (h != IntPtr.Zero && SetWaitableTimer(h, ref due, 0, IntPtr.Zero, IntPtr.Zero, false)) WaitForSingleObject(h, 200);
                            else Thread.Sleep((int)Math.Max(1, left));
                        }
                        next += step;
                        double now = sw.Elapsed.TotalMilliseconds;
                        if (next < now) next = now + step;                                  // fell behind: carry on from here, no catching up
                        if (run && Interlocked.Exchange(ref waiting, 1) == 0) ui.BeginInvoke(System.Windows.Threading.DispatcherPriority.Render, go);
                    }
                } catch { } finally { if (h != IntPtr.Zero) CloseHandle(h); }
            });
            th.IsBackground = true; th.Name = "NtStageBeat"; th.Start();
        }
        public void Stop() { run = false; }
    }

    public class Viz {
        public const int MAXB = 128;   // most bars
        public const int ND = 60;      // specks of floating light
        readonly Canvas bars, ringC, dustC, waveC;
        readonly FrameworkElement cover, bg, glowBox;
        readonly ScaleTransform glowZoom, pulse;
        readonly Sheet barSheet = new Sheet(), dustSheet = new Sheet();
        readonly Brush[] barFill = new Brush[MAXB], capFill = new Brush[MAXB];
        readonly Sheet ringSheet = new Sheet();
        const int RSHADES = 24;        // how many steps of see-through the ring's lines come in
        readonly Color[] spokeCol = new Color[MAXB * 2];
        readonly Dictionary<int, Pen> spokePen = new Dictionary<int, Pen>();   // made when first needed, emptied when the look changes
        double spokeTh = 3;
        const int SHADES = 48;         // how many steps of see-through the specks of light come in
        readonly ImageSource[] dustFill = new ImageSource[SHADES + 1];
        readonly System.Windows.Shapes.Path wave, waveLine;
        readonly double[] dx = new double[ND], dy = new double[ND], dv = new double[ND], ds = new double[ND], dph = new double[ND];
        readonly float[] raw = new float[MAXB];
        readonly float[] sm = new float[MAXB];
        readonly float[] tmp = new float[MAXB];
        readonly float[] capY = new float[MAXB];
        readonly float[] seed = new float[MAXB];
        readonly Stopwatch clock = Stopwatch.StartNew();
        readonly Random rnd = new Random(11);
        double lastT = 0, turn = 0;
        // (1.9.5) how smooth it really is, for the log: frames drawn, frames that came more than 50 ms late, the worst gap
        public int Frames, Slow; public double Worst;
        int laidOut = -1, laidStyle = -1;
        bool on = false;
        float beat = 0f, avgLowSlow = 0f, wake = 0f;
        Color accent = Colors.OrangeRed, coverCol = Colors.OrangeRed;

        // --- the settings (gear > Full screen), changed live ---
        public int Style = 0;          // 0 bars, 1 mirrored bars, 2 wave, 3 ring, 4 calm
        public int BarCount = 64;         // how many bars
        public int ColorMode = 0;      // 0 theme color, 1 the cover's color, 2 rainbow, 3 color to white
        public double Lively = 1.0;    // how big the motion is, 0.4 .. 2
        public double Smooth = 0.6;    // 0 snappy .. 1 silky
        public double GlowAmount = 1.0;
        public double Brightness = 0.55;
        public bool Caps = true, Dust = true, Beat = true, Spin = false;
        public bool Playing = true;
        public float Level = 0f;
        // 1.8: more that moves with the music, set from the script (null = not shown): two speakers whose box and
        // cone bump with the bass, a soft flash on big beats, and the dancer picture in the corner.
        public ScaleTransform SpeakerL, SpeakerR, ConeL, ConeR, DancerPulse;
        public UIElement Flash;
        public bool Speakers = false, FlashOn = false;

        // (1.9.7) musical notes that float up out of the speakers: a few all the time, more on the beat
        public bool Notes = false;
        Canvas noteC; FrameworkElement boxL, boxR;
        const int NN = 36, NSHADES = 16;
        readonly Sheet noteSheet = new Sheet();
        readonly double[] nAge = new double[NN], nLife = new double[NN], nX = new double[NN], nY = new double[NN], nVx = new double[NN],
                          nVy = new double[NN], nSize = new double[NN], nPh = new double[NN], nTilt = new double[NN];
        readonly int[] nKind = new int[NN], nHue = new int[NN];
        double noteWait = 0; bool noteSide = false, noteArmed = true, noteShown = false;
        static readonly int[] noteChar = { 0x266A, 0x266B, 0x2669, 0x266C };      // the four note signs
        static readonly byte[][] noteMask = new byte[4][];
        readonly Dictionary<int, ImageSource> notePic = new Dictionary<int, ImageSource>();
        public void AttachNotes(Canvas canvas, FrameworkElement left, FrameworkElement right) {
            noteC = canvas; boxL = left; boxR = right; noteC.Children.Add(noteSheet);
            for (int i = 0; i < NN; i++) nAge[i] = -1;
        }
        // (1.9.7) the record player: the record turns, the arm follows the song
        public bool Vinyl = false;
        public RotateTransform Record, Arm;
        double spin = 0, armAt = -4;

        FrameworkElement prog; double progMax = 0, progPos = 0, progLen = 0, progAt = 0; bool progRun = false;

        public Viz(Canvas bars, Canvas ring, Canvas dustCanvas, Canvas waveCanvas, FrameworkElement cover, FrameworkElement background,
                   FrameworkElement glowBox, ScaleTransform glowZoom, ScaleTransform pulse) {
            this.bars = bars; this.ringC = ring; this.dustC = dustCanvas; this.waveC = waveCanvas; this.cover = cover; this.bg = background;
            this.glowBox = glowBox; this.glowZoom = glowZoom; this.pulse = pulse;
            for (int i = 0; i < MAXB; i++) seed[i] = (float)rnd.NextDouble() * 6.28f;
            bars.Children.Add(barSheet);
            ringC.Children.Add(ringSheet);
            wave = new System.Windows.Shapes.Path(); wave.IsHitTestVisible = false; waveC.Children.Add(wave);
            waveLine = new System.Windows.Shapes.Path(); waveLine.IsHitTestVisible = false; waveLine.StrokeThickness = 3;
            waveLine.StrokeLineJoin = PenLineJoin.Round; waveC.Children.Add(waveLine);
            for (int i = 0; i < ND; i++) dx[i] = -1;
            dustC.Children.Add(dustSheet);
            Paint();
        }

        public void SetColors(Color theme, Color fromCover) { accent = theme; coverCol = fromCover; Paint(); }
        public void Refresh() { laidOut = -1; Paint(); }

        Color Base() { return ColorMode == 1 ? coverCol : accent; }
        static byte Lift(byte v) { return (byte)Math.Min(255, v + (255 - v) / 2); }
        static Color Mix(Color a, Color b, double t) {
            return Color.FromRgb((byte)(a.R + (b.R - a.R) * t), (byte)(a.G + (b.G - a.G) * t), (byte)(a.B + (b.B - a.B) * t));
        }
        static Color Hue(double h) {
            h = (h % 1 + 1) % 1 * 6; int i = (int)h; double f = h - i;
            double q = 1 - f; double r = 0, g = 0, b = 0;
            switch (i) { case 0: r = 1; g = f; break; case 1: r = q; g = 1; break; case 2: g = 1; b = f; break;
                         case 3: g = q; b = 1; break; case 4: r = f; b = 1; break; default: r = 1; b = q; break; }
            return Color.FromRgb((byte)(80 + 175 * r), (byte)(80 + 175 * g), (byte)(80 + 175 * b));
        }
        // the color of bar i of n
        Color ColorAt(int i, int n) {
            double t = n <= 1 ? 0 : (double)i / (n - 1);
            if (ColorMode == 2) return Hue(t * 0.85);
            if (ColorMode == 3) return Mix(accent, Colors.White, t * 0.85);
            return Base();
        }

        void Paint() {
            int n = Math.Max(8, Math.Min(MAXB, BarCount));
            Color last = Colors.Transparent;
            for (int i = 0; i < MAXB; i++) {
                int idx = Style == 1 ? Math.Abs(i - n / 2) * 2 : i;     // mirrored: the middle is the low notes
                Color c = ColorAt(Math.Min(idx, n - 1), n);
                if (i > 0 && c == last) { barFill[i] = barFill[i - 1]; capFill[i] = capFill[i - 1]; continue; }     // the same color is made once
                last = c;
                var g = new ImageBrush(Fade(c)); g.Freeze(); barFill[i] = g;
                var cb = new SolidColorBrush(Color.FromArgb(240, Lift(c.R), Lift(c.G), Lift(c.B))); cb.Freeze(); capFill[i] = cb;
            }
            for (int i = 0; i < MAXB * 2; i++) {
                Color c = ColorAt(i < MAXB ? i : MAXB * 2 - 1 - i, MAXB);
                if (ColorMode == 2) c = Hue((double)i / (MAXB * 2));
                spokeCol[i] = c;
            }
            spokePen.Clear(); notePic.Clear();
            Color b0 = Base();
            var wf = new LinearGradientBrush(); wf.StartPoint = new Point(0, 0); wf.EndPoint = new Point(ColorMode >= 2 ? 1 : 0, 1);
            if (ColorMode == 2) { for (int k = 0; k <= 6; k++) { var h = Hue(k / 7.0); wf.GradientStops.Add(new GradientStop(Color.FromArgb(150, h.R, h.G, h.B), k / 6.0)); } }
            else if (ColorMode == 3) { wf.GradientStops.Add(new GradientStop(Color.FromArgb(150, b0.R, b0.G, b0.B), 0)); wf.GradientStops.Add(new GradientStop(Color.FromArgb(90, 255, 255, 255), 1)); }
            else { wf.GradientStops.Add(new GradientStop(Color.FromArgb(150, b0.R, b0.G, b0.B), 0)); wf.GradientStops.Add(new GradientStop(Color.FromArgb(10, b0.R, b0.G, b0.B), 1)); }
            wf.Freeze(); wave.Fill = wf;
            var wl = new SolidColorBrush(Color.FromArgb(255, Lift(b0.R), Lift(b0.G), Lift(b0.B))); wl.Freeze(); waveLine.Stroke = wl;
            // little pictures of a soft dot, from hardly there to full, shared by every speck
            for (int i = 1; i <= SHADES; i++) dustFill[i] = SoftDot(Color.FromRgb(Lift(b0.R), Lift(b0.G), Lift(b0.B)), b0, (double)i / SHADES);
            var gh = glowBox as Panel;                  // (1.9.6) the glow sits inside a holder that keeps its finished picture
            var gb = (gh != null && gh.Children.Count > 0 ? gh.Children[0] : glowBox) as Border;
            if (gb != null) { var gs = new SolidColorBrush(b0); gs.Freeze(); gb.Background = gs; }
        }

        // (1.9.6) the fade on a bar (its color at the top, see-through at the bottom) as a small ready-made picture. A live
        // gradient is worked out and sent to the graphics card again for every bar in every frame: three quarters of
        // everything the full screen cost. The picture is sent once.
        static BitmapSource Fade(Color c) {
            const int H = 256;
            var px = new byte[2 * H * 4];
            for (int y = 0; y < H; y++) {
                double a = (255 - 205.0 * (y + 0.5) / H) / 255;
                for (int x = 0; x < 2; x++) {
                    int o = (y * 2 + x) * 4;
                    px[o] = (byte)Math.Round(c.B * a); px[o + 1] = (byte)Math.Round(c.G * a); px[o + 2] = (byte)Math.Round(c.R * a); px[o + 3] = (byte)Math.Round(255 * a);
                }
            }
            var b = BitmapSource.Create(2, H, 96, 96, PixelFormats.Pbgra32, null, px, 8);
            b.Freeze();
            return b;
        }
        static BitmapSource SoftDot(Color mid, Color edge, double strength) {
            const int S = 32;
            var px = new byte[S * S * 4];
            for (int y = 0; y < S; y++)
                for (int x = 0; x < S; x++) {
                    double rx = (x + 0.5) / S * 2 - 1, ry = (y + 0.5) / S * 2 - 1, r = Math.Min(1, Math.Sqrt(rx * rx + ry * ry)), a = (1 - r) * strength;
                    int o = (y * S + x) * 4;
                    px[o] = (byte)((mid.B + (edge.B - mid.B) * r) * a); px[o + 1] = (byte)((mid.G + (edge.G - mid.G) * r) * a);
                    px[o + 2] = (byte)((mid.R + (edge.R - mid.R) * r) * a); px[o + 3] = (byte)(255 * a);
                }
            var b = BitmapSource.Create(S, S, 96, 96, PixelFormats.Pbgra32, null, px, S * 4);
            b.Freeze();
            return b;
        }

        public void AttachProgress(FrameworkElement bar, double maxWidth) { prog = bar; progMax = maxWidth; }
        public void SetProgress(double pos, double len, bool running) {
            progPos = pos; progLen = len; progRun = running; progAt = clock.Elapsed.TotalSeconds;
        }

        // (1.9.6) 30 frames a second. It used to draw as fast as the PC could go (60-90 a second on a 240 Hz screen), so the
        // window had no time left for anything else.
        Beat beatClock;
        public void Start() { if (on) return; on = true; beatClock = new Beat(bars.Dispatcher, 30, Tick); }
        public void Stop() { if (!on) return; on = false; if (beatClock != null) { beatClock.Stop(); beatClock = null; } }

        void Tick() { if (!on) return; try { Frame(); } catch { } }

        void Frame() {
            double t = clock.Elapsed.TotalSeconds;
            if (lastT > 0) { double gap = t - lastT; Frames++; if (gap > 0.05) Slow++; if (gap > Worst) Worst = gap; }
            double dt = Math.Max(0.001, Math.Min(0.1, t - lastT)); lastT = t;
            int n = Math.Max(8, Math.Min(MAXB, BarCount));
            if (Style == 2) n = Math.Min(n, 64);
            bool real = Audio.Bands(raw, n);
            if (!real) {
                // no sound to read: move with the volume meter, or a slow calm wave while music plays
                float lvl = Audio.Peak > 0.001f ? Math.Min(1f, Audio.Peak * 1.4f) : (Playing ? 0.28f : 0f);
                for (int i = 0; i < n; i++) {
                    double w = 0.5 + 0.5 * Math.Sin(t * (1.4 + (i % 9) * 0.19) + seed[i]);
                    double w2 = 0.5 + 0.5 * Math.Sin(t * 0.6 + i * 0.3);
                    double tilt = 1.0 - 0.45 * i / n;
                    raw[i] = (float)(lvl * tilt * (0.3 + 0.45 * w + 0.25 * w2));
                }
            }
            wake = Math.Min(1f, wake + (float)(dt * 1.0));
            float gain = (float)Lively * wake * (Playing ? 1f : 0.2f);
            // smoothing over time: rise fast, fall gently; "silky" falls slower and blends neighbours
            double attack = 0.65 - 0.35 * Smooth, release = 0.22 - 0.18 * Smooth;
            float up = (float)(1 - Math.Pow(1 - attack, dt * 60)), down = (float)(1 - Math.Pow(1 - release, dt * 60));
            for (int i = 0; i < n; i++) tmp[i] = Math.Min(1f, raw[i] * gain);
            int passes = Smooth > 0.66 ? 2 : (Smooth > 0.25 ? 1 : 0);
            for (int p = 0; p < passes; p++) {
                float prev = tmp[0];
                for (int i = 0; i < n; i++) {
                    float cur = tmp[i], next = i + 1 < n ? tmp[i + 1] : cur;
                    tmp[i] = 0.25f * prev + 0.5f * cur + 0.25f * next; prev = cur;
                }
            }
            float total = 0;
            for (int i = 0; i < n; i++) {
                float v = tmp[i], s = sm[i];
                s += (v - s) * (v > s ? up : down);
                sm[i] = s; total += s;
                if (s > capY[i]) capY[i] = s; else capY[i] = Math.Max(s, capY[i] - (float)(dt * (0.25 + 0.3 * (1 - Smooth))));
            }
            int lowN = Math.Max(2, n / 8);
            float avgLow = 0; for (int i = 0; i < lowN; i++) avgLow += sm[i]; avgLow /= lowN;
            avgLowSlow += (avgLow - avgLowSlow) * (float)Math.Min(1, dt * 2.5);
            float kick = Math.Max(0, avgLow - avgLowSlow - 0.04f) * 3f;
            beat = Math.Max(beat - (float)(dt * 2.6), Math.Min(1f, kick));
            float lv = (total / n) * 0.5f + avgLow * 0.5f;
            Level += (lv - Level) * (float)Math.Min(1, dt * 6);

            // the glow behind the cover (a soft colored shape that only changes size and strength: cheap)
            if (glowBox != null) glowBox.Opacity = Math.Min(1, GlowAmount * (0.25 + 0.55 * Level + 0.2 * beat));
            if (glowZoom != null) { double gz = 1.04 + 0.10 * Level * GlowAmount + 0.05 * beat; glowZoom.ScaleX = gz; glowZoom.ScaleY = gz; }
            if (pulse != null) { double z = Beat ? 1 + 0.02 * avgLow + 0.025 * beat : 1; pulse.ScaleX = z; pulse.ScaleY = z; }
            if (bg != null) bg.Opacity = Math.Min(1, Brightness + 0.12 * Level + 0.06 * beat);
            if (Speakers) {
                double box = 1 + 0.05 * avgLow * Lively + 0.07 * beat;
                double cone = 1 + 0.16 * avgLow * Lively + 0.22 * beat;
                if (SpeakerL != null) { SpeakerL.ScaleX = box; SpeakerL.ScaleY = box; }
                if (SpeakerR != null) { SpeakerR.ScaleX = box; SpeakerR.ScaleY = box; }
                if (ConeL != null) { ConeL.ScaleX = cone; ConeL.ScaleY = cone; }
                if (ConeR != null) { ConeR.ScaleX = cone; ConeR.ScaleY = cone; }
            }
            if (Vinyl) DrawVinyl(t, dt);
            if (noteC != null) DrawNotes(dt);
            if (Flash != null) Flash.Opacity = FlashOn ? 0.16 * beat * beat : 0.0;
            if (DancerPulse != null) { double dz = 1 + 0.10 * beat + 0.04 * avgLow; DancerPulse.ScaleX = dz; DancerPulse.ScaleY = dz; }

            if (Style != laidStyle) { laidStyle = Style; laidOut = -1; Paint(); }
            bars.Visibility = (Style == 0 || Style == 1) ? Visibility.Visible : Visibility.Collapsed;
            waveC.Visibility = Style == 2 ? Visibility.Visible : Visibility.Collapsed;
            ringC.Visibility = Style == 3 ? Visibility.Visible : Visibility.Collapsed;
            if (Style == 0 || Style == 1) DrawBars(n);
            else if (Style == 2) DrawWave(n);
            else if (Style == 3) DrawRing(n, dt);
            dustC.Visibility = Dust ? Visibility.Visible : Visibility.Collapsed;
            if (Dust) DrawDust(t, dt);
            DrawProgress(t);
        }

        void DrawBars(int n) {
            double W = bars.ActualWidth, H = bars.ActualHeight;
            if (W <= 0 || H <= 0) return;
            double slot = W / n, bw = Math.Max(2, slot * 0.62);
            if (laidOut != n) { laidOut = n; Paint(); }
            double r = Math.Min(4, bw / 2);
            int half = n / 2;
            using (var g = barSheet.Open()) {
                for (int i = 0; i < n; i++) {
                    // mirrored: the low notes in the middle, spreading out to both sides
                    int b = Style == 1 ? Math.Min(n - 1, Math.Abs(i - half) * 2) : i;
                    double x = i * slot + (slot - bw) / 2, h = sm[b] * H;
                    if (h >= 2) g.DrawRoundedRectangle(barFill[i], null, new Rect(x, H - h, bw, h), r, r);
                    double cy = capY[b] * H;
                    if (Caps && cy >= 6) g.DrawRoundedRectangle(capFill[i], null, new Rect(x, H - cy - 7, bw, 3), 1.5, 1.5);
                }
            }
        }

        // a smooth filled wave along the bottom (a curve through the bands)
        void DrawWave(int n) {
            double W = waveC.ActualWidth, H = waveC.ActualHeight;
            if (W <= 0 || H <= 0) return;
            var pts = new Point[n + 2];
            pts[0] = new Point(0, H - sm[0] * H * 0.9);
            for (int i = 0; i < n; i++) pts[i + 1] = new Point((i + 0.5) * W / n, H - Math.Max(0, sm[i]) * H * 0.9);
            pts[n + 1] = new Point(W, H - sm[n - 1] * H * 0.9);
            var line = new StreamGeometry();
            var fill = new StreamGeometry();
            using (var a = line.Open()) Curve(a, pts, false, W, H);
            using (var b = fill.Open()) Curve(b, pts, true, W, H);
            line.Freeze(); fill.Freeze();
            waveLine.Data = line; wave.Data = fill;
        }
        static void Curve(StreamGeometryContext g, Point[] p, bool closed, double W, double H) {
            g.BeginFigure(closed ? new Point(0, H) : p[0], closed, closed);
            if (closed) g.LineTo(p[0], false, false);
            for (int i = 0; i < p.Length - 1; i++) {
                Point p0 = p[Math.Max(0, i - 1)], p1 = p[i], p2 = p[i + 1], p3 = p[Math.Min(p.Length - 1, i + 2)];
                var c1 = new Point(p1.X + (p2.X - p0.X) / 6, p1.Y + (p2.Y - p0.Y) / 6);
                var c2 = new Point(p2.X - (p3.X - p1.X) / 6, p2.Y - (p3.Y - p1.Y) / 6);
                g.BezierTo(c1, c2, p2, true, true);
            }
            if (closed) g.LineTo(new Point(W, H), false, false);
        }

        Pen SpokePen(int i, int shade) {
            Color c = spokeCol[i];
            int key = (shade << 24) | (c.R << 16) | (c.G << 8) | c.B;
            Pen p;
            if (spokePen.TryGetValue(key, out p)) return p;
            var b = new SolidColorBrush(Color.FromArgb((byte)(255 * shade / RSHADES), c.R, c.G, c.B)); b.Freeze();
            p = new Pen(b, spokeTh); p.StartLineCap = PenLineCap.Round; p.EndLineCap = PenLineCap.Round; p.Freeze();
            spokePen[key] = p;
            return p;
        }
        void DrawRing(int n, double dt) {
            if (cover.ActualWidth <= 0) return;
            Point c;
            try { c = cover.TranslatePoint(new Point(cover.ActualWidth / 2, cover.ActualHeight / 2), ringC); } catch { return; }
            int m = Math.Min(MAXB * 2, n * 2);
            if (laidOut != m) {
                laidOut = m;
                spokeTh = Math.Max(2, Math.Min(5, 900.0 / m)); spokePen.Clear();
            }
            if (Spin) turn += dt * 0.12 * (0.4 + Level);
            double r0 = Math.Max(cover.ActualWidth, cover.ActualHeight) * 0.5 * 1.15 + 14 + 8 * beat;
            int half = m / 2;
            using (var g = ringSheet.Open())
            for (int i = 0; i < m; i++) {
                int k = i < half ? i : m - 1 - i;           // mirrored, so the ring is symmetrical
                int b = Math.Min(n - 1, (int)((double)k / half * n));
                double v = sm[b];
                double a = turn + 2 * Math.PI * i / m - Math.PI / 2;
                double len = 3 + v * Math.Min(190, r0 * 0.9);
                double ca = Math.Cos(a), sa = Math.Sin(a);
                double op = 0.3 + 0.7 * Math.Min(1, v * 1.4);
                g.DrawLine(SpokePen(i, (int)Math.Round(op * RSHADES)), new Point(c.X + ca * r0, c.Y + sa * r0),
                           new Point(c.X + ca * (r0 + len), c.Y + sa * (r0 + len)));
            }
        }

        // soft specks drifting up, faster and brighter when the music is loud
        void DrawDust(double t, double dt) {
            double W = dustC.ActualWidth, H = dustC.ActualHeight;
            if (W <= 0 || H <= 0) return;
            using (var g = dustSheet.Open())
            for (int i = 0; i < ND; i++) {
                if (dx[i] < 0 || dy[i] < -40) {
                    bool first = dx[i] < 0;
                    dx[i] = rnd.NextDouble() * W;
                    dy[i] = first ? rnd.NextDouble() * H : H + rnd.NextDouble() * 60;
                    dv[i] = 10 + rnd.NextDouble() * 24;
                    ds[i] = 3 + rnd.NextDouble() * 10;
                    dph[i] = rnd.NextDouble() * 6.28;
                }
                double speed = dv[i] * (0.35 + 1.4 * Level * Lively + 1.2 * beat) * (Playing ? 1 : 0.3);
                dy[i] -= speed * dt;
                double sway = Math.Sin(t * 0.5 + dph[i]) * 20;
                double edge = Math.Min(1, Math.Min(dy[i] / 140.0, (H - dy[i]) / 140.0));
                int shade = (int)Math.Round(SHADES * Math.Max(0, Math.Min(1, Math.Max(0, edge) * (0.12 + 0.45 * Level + 0.25 * beat) * wake)));
                if (shade > 0) g.DrawImage(dustFill[shade], new Rect(dx[i] + sway, dy[i], ds[i], ds[i]));
            }
        }

        // 33 turns a minute while it plays; it winds down when the music is paused and the arm goes back to its rest.
        // With no song length the arm stays near the start.
        void DrawVinyl(double t, double dt) {
            spin += ((Playing ? 200.0 : 0.0) - spin) * Math.Min(1, dt * 2.2);
            if (Record != null && spin > 0.5) Record.Angle = (Record.Angle + spin * dt) % 360;
            double want = -4;
            if (Playing) {
                double p = progLen > 0 ? Math.Max(0, Math.Min(1, (progPos + (progRun ? t - progAt : 0)) / progLen)) : 0;
                want = 9 + 25 * p;
            }
            armAt += (want - armAt) * Math.Min(1, dt * 3);
            if (Arm != null && Math.Abs(Arm.Angle - armAt) > 0.01) Arm.Angle = armAt;
        }

        // the shape of each note, drawn once
        static byte[] NoteMask(int kind) {
            if (noteMask[kind] != null) return noteMask[kind];
            const int S = 64;
            // (a PC without that font gets round dots instead of notes)
            Geometry geo = null;
            try {
                GlyphTypeface gt; ushort gi;
                if (new Typeface("Segoe UI Symbol").TryGetGlyphTypeface(out gt) && gt.CharacterToGlyphMap.TryGetValue(noteChar[kind], out gi)) geo = gt.GetGlyphOutline(gi, 52, 52);
            } catch { }
            if (geo == null || geo.Bounds.IsEmpty) geo = new EllipseGeometry(new Point(0, 0), 10, 10);
            var box = geo.Bounds;
            var dv = new DrawingVisual();
            using (var g = dv.RenderOpen()) {
                double z = Math.Min(54 / box.Width, 54 / box.Height);
                g.PushTransform(new TranslateTransform(S / 2.0, S / 2.0)); g.PushTransform(new ScaleTransform(z, z));
                g.PushTransform(new TranslateTransform(-box.X - box.Width / 2, -box.Y - box.Height / 2));
                g.DrawGeometry(Brushes.White, null, geo);
            }
            var r = new RenderTargetBitmap(S, S, 96, 96, PixelFormats.Pbgra32); r.Render(dv);
            var px = new byte[S * S * 4]; r.CopyPixels(px, S * 4, 0);
            var a = new byte[S * S]; for (int i = 0; i < a.Length; i++) a[i] = px[i * 4 + 3];
            return noteMask[kind] = a;
        }
        ImageSource NotePic(int kind, int hue, int shade) {
            int key = kind * 10000 + hue * 100 + shade;
            ImageSource got;
            if (notePic.TryGetValue(key, out got)) return got;
            const int S = 64;
            Color b = Base(), c = ColorMode == 2 ? Hue(hue / 8.0) : (hue % 2 == 0 ? b : Color.FromRgb(Lift(b.R), Lift(b.G), Lift(b.B)));
            var m = NoteMask(kind); var px = new byte[S * S * 4]; double k = (double)shade / NSHADES / 255;
            for (int i = 0; i < m.Length; i++) {
                double a = m[i] * k; int o = i * 4;
                px[o] = (byte)(c.B * a); px[o + 1] = (byte)(c.G * a); px[o + 2] = (byte)(c.R * a); px[o + 3] = (byte)(255 * a);
            }
            var pic = BitmapSource.Create(S, S, 96, 96, PixelFormats.Pbgra32, null, px, S * 4); pic.Freeze();
            notePic[key] = pic;
            return pic;
        }
        void NewNote() {
            int i = 0; while (i < NN && nAge[i] >= 0) i++;
            if (i == NN) return;
            noteSide = !noteSide;
            var box = noteSide ? boxL : boxR;
            if (box == null || box.ActualWidth <= 0) return;
            // out of the big cone
            Point p = box.TranslatePoint(new Point(box.ActualWidth / 2, box.ActualHeight * 0.67), noteC);
            double inward = noteSide ? 1 : -1;
            nAge[i] = 0; nLife[i] = 3.2 + rnd.NextDouble() * 1.8;
            nX[i] = p.X + (rnd.NextDouble() - 0.5) * 50; nY[i] = p.Y + (rnd.NextDouble() - 0.5) * 30;
            nVx[i] = inward * (14 + rnd.NextDouble() * 60); nVy[i] = -(70 + rnd.NextDouble() * 70);
            nSize[i] = 42 + rnd.NextDouble() * 34; nPh[i] = rnd.NextDouble() * 6.28; nTilt[i] = (rnd.NextDouble() - 0.5) * 24;
            nKind[i] = rnd.Next(4); nHue[i] = rnd.Next(8);
        }
        void DrawNotes(double dt) {
            bool go = Notes && Speakers;
            if (!go && !noteShown) return;
            if (go && Playing && Level > 0.02) {
                noteWait -= dt * (0.6 + 2.2 * Level);
                if (noteWait <= 0) { NewNote(); noteWait = 0.7 + rnd.NextDouble() * 0.5; }
                if (beat > 0.35 && noteArmed) { noteArmed = false; NewNote(); NewNote(); }
                if (beat < 0.2) noteArmed = true;
            }
            bool any = false;
            using (var g = noteSheet.Open())
                for (int i = 0; i < NN; i++) {
                    if (nAge[i] < 0) continue;
                    nAge[i] += dt;
                    double q = nAge[i] / nLife[i];
                    if (q >= 1 || !go) { nAge[i] = -1; continue; }
                    any = true;
                    nX[i] += nVx[i] * dt; nY[i] += nVy[i] * dt;
                    double sway = Math.Sin(nAge[i] * 2.2 + nPh[i]);
                    double grow = Math.Min(1, nAge[i] / 0.35), z = nSize[i] * (0.35 + 0.65 * grow);
                    double see = 0.95 * Math.Min(1, nAge[i] / 0.25) * Math.Min(1, (1 - q) / 0.45);
                    int shade = (int)Math.Round(NSHADES * see);
                    if (shade <= 0) continue;
                    double x = nX[i] + sway * 16, y = nY[i];
                    g.PushTransform(new RotateTransform(nTilt[i] + sway * 12, x, y));
                    g.DrawImage(NotePic(nKind[i], nHue[i], shade), new Rect(x - z / 2, y - z / 2, z, z));
                    g.Pop();
                }
            noteShown = any;
        }

        void DrawProgress(double t) {
            if (prog == null) return;
            if (progLen <= 0) { prog.Width = 0; return; }
            double p = progPos + (progRun ? t - progAt : 0);
            prog.Width = progMax * Math.Max(0, Math.Min(1, p / progLen));
        }

        // --- pictures ---
        // a soft, blurred copy of the cover for the background, made once per song (so nothing blurs per frame)
        public static BitmapSource Soften(BitmapSource src) {
            if (src == null) return null;
            const int S = 48;
            var small = new TransformedBitmap(src, new ScaleTransform((double)S / src.PixelWidth, (double)S / src.PixelHeight));
            var conv = new FormatConvertedBitmap(small, PixelFormats.Bgra32, null, 0);
            int w = conv.PixelWidth, h = conv.PixelHeight, stride = w * 4;
            var px = new byte[stride * h];
            conv.CopyPixels(px, stride, 0);
            var tmpb = new byte[px.Length];
            for (int pass = 0; pass < 3; pass++) {
                BoxBlur(px, tmpb, w, h, 3, true);
                BoxBlur(tmpb, px, w, h, 3, false);
            }
            var outb = BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgra32, null, px, stride);
            outb.Freeze();
            return outb;
        }
        static void BoxBlur(byte[] src, byte[] dst, int w, int h, int r, bool horizontal) {
            for (int y = 0; y < h; y++)
                for (int x = 0; x < w; x++)
                    for (int ch = 0; ch < 4; ch++) {
                        int sum = 0, cnt = 0;
                        for (int k = -r; k <= r; k++) {
                            int xx = horizontal ? Math.Max(0, Math.Min(w - 1, x + k)) : x;
                            int yy = horizontal ? y : Math.Max(0, Math.Min(h - 1, y + k));
                            sum += src[(yy * w + xx) * 4 + ch]; cnt++;
                        }
                        dst[(y * w + x) * 4 + ch] = (byte)(sum / cnt);
                    }
        }
        // the cover's main color: its most colorful bright shade, so bars in "cover color" stand out
        public static Color Dominant(BitmapSource src) {
            if (src == null) return Colors.OrangeRed;
            var small = new TransformedBitmap(src, new ScaleTransform(24.0 / src.PixelWidth, 24.0 / src.PixelHeight));
            var conv = new FormatConvertedBitmap(small, PixelFormats.Bgra32, null, 0);
            int w = conv.PixelWidth, h = conv.PixelHeight, stride = w * 4;
            var px = new byte[stride * h];
            conv.CopyPixels(px, stride, 0);
            double best = -1; Color pick = Colors.OrangeRed;
            double rs = 0, gs = 0, bs = 0, ws = 0;
            for (int i = 0; i < px.Length; i += 4) {
                int b = px[i], g = px[i + 1], r = px[i + 2];
                int mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b));
                double sat = mx == 0 ? 0 : (mx - mn) / (double)mx;
                double score = sat * sat * (mx / 255.0);
                rs += r * score; gs += g * score; bs += b * score; ws += score;
                if (score > best) { best = score; pick = Color.FromRgb((byte)r, (byte)g, (byte)b); }
            }
            Color c = ws > 0.5 ? Color.FromRgb((byte)(rs / ws), (byte)(gs / ws), (byte)(bs / ws)) : pick;
            // bright enough to glow on a dark screen
            int top = Math.Max(c.R, Math.Max(c.G, c.B));
            if (top < 200 && top > 0) { double k = 220.0 / top; c = Color.FromRgb((byte)Math.Min(255, c.R * k), (byte)Math.Min(255, c.G * k), (byte)Math.Min(255, c.B * k)); }
            if (top == 0) c = Colors.OrangeRed;
            return c;
        }
    }

    // ---- the PLAYER's own volume (1.8.2: moved here from Volume.cs) ----------------------------------------
    // Only the player's entry in Windows' Volume Mixer: never the master volume, a device, a driver or another app.
    // IAudioSessionManager's two methods come first in the table, then IAudioSessionManager2's
    [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionManager2 {
        [PreserveSig] int GetAudioSessionControl(IntPtr sessionGuid, int flags, out IntPtr control);
        [PreserveSig] int GetSimpleAudioVolume(IntPtr sessionGuid, int flags, out IntPtr volume);
        [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator sessions);
    }

    [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionEnumerator {
        [PreserveSig] int GetCount(out int count);
        [PreserveSig] int GetSession(int index, out IAudioSessionControl2 session);
    }

    // IAudioSessionControl's nine methods, then IAudioSessionControl2's (only GetProcessId is used)
    [ComImport, Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IAudioSessionControl2 {
        [PreserveSig] int GetState(out int state);
        [PreserveSig] int GetDisplayName(out IntPtr name);
        [PreserveSig] int SetDisplayName(IntPtr name, IntPtr context);
        [PreserveSig] int GetIconPath(out IntPtr path);
        [PreserveSig] int SetIconPath(IntPtr path, IntPtr context);
        [PreserveSig] int GetGroupingParam(out Guid group);
        [PreserveSig] int SetGroupingParam(IntPtr group, IntPtr context);
        [PreserveSig] int RegisterAudioSessionNotification(IntPtr client);
        [PreserveSig] int UnregisterAudioSessionNotification(IntPtr client);
        [PreserveSig] int GetSessionIdentifier(out IntPtr id);
        [PreserveSig] int GetSessionInstanceIdentifier(out IntPtr id);
        [PreserveSig] int GetProcessId(out uint pid);
    }

    [ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ISimpleAudioVolume {
        [PreserveSig] int SetMasterVolume(float level, ref Guid context);
        [PreserveSig] int GetMasterVolume(out float level);
        [PreserveSig] int SetMute(int mute, ref Guid context);
        [PreserveSig] int GetMute(out int mute);
    }

    public static class AppVolume {
        public static string Error = "";
        static Guid ctx = Guid.Empty;
        static List<ISimpleAudioVolume> cache; static string cacheKey = ""; static int cacheAt = 0;
        // (1.9.5) a program's name, looked up once and remembered. Asking Windows for it means reading the whole
        // process list, and doing that for every mixer entry every 4 seconds froze the window for about a quarter
        // of a second each time (the full screen showed it as a little stutter).
        static Dictionary<uint, string> pidNames = new Dictionary<uint, string>();

        // every mixer entry (on every active output) whose process is one of these names, e.g. "AppleMusic"
        static List<ISimpleAudioVolume> Find(string[] names) {
            var found = new List<ISimpleAudioVolume>();
            if (names == null || names.Length == 0) return found;
            // (1.8.5) looking through every output and every program each time made the slider crawl:
            // what was found is kept for a few seconds
            string key = string.Join("|", names);
            int now = Environment.TickCount;
            if (cache != null && cache.Count > 0 && key == cacheKey && unchecked(now - cacheAt) < 4000) return cache;
            IMMDeviceEnumerator en = null; IMMDeviceCollection all = null;
            var seenPids = new Dictionary<uint, bool>();
            try {
                en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCo();
                if (en.EnumAudioEndpoints(0, 1, out all) != 0 || all == null) return found;   // render, active
                uint n; all.GetCount(out n);
                Guid iid = typeof(IAudioSessionManager2).GUID;
                for (uint i = 0; i < n; i++) {
                    IMMDevice dev;
                    if (all.Item(i, out dev) != 0 || dev == null) continue;
                    object o;
                    if (dev.Activate(ref iid, 23, IntPtr.Zero, out o) != 0 || o == null) continue;
                    var mgr = (IAudioSessionManager2)o;
                    IAudioSessionEnumerator sessions;
                    if (mgr.GetSessionEnumerator(out sessions) != 0 || sessions == null) continue;
                    int count; sessions.GetCount(out count);
                    for (int s = 0; s < count; s++) {
                        IAudioSessionControl2 ctl;
                        if (sessions.GetSession(s, out ctl) != 0 || ctl == null) continue;
                        uint pid; if (ctl.GetProcessId(out pid) != 0 || pid == 0) continue;
                        seenPids[pid] = true;
                        string pname;
                        if (!pidNames.TryGetValue(pid, out pname)) {
                            try { pname = Process.GetProcessById((int)pid).ProcessName; } catch { continue; }
                            pidNames[pid] = pname;
                        }
                        foreach (var want in names) {
                            // a name ending in * matches the start ("AMP*" = Apple's helper processes)
                            bool hit = want.EndsWith("*")
                                ? pname.StartsWith(want.TrimEnd('*'), StringComparison.OrdinalIgnoreCase)
                                : string.Equals(pname, want, StringComparison.OrdinalIgnoreCase);
                            if (hit) {
                                var vol = ctl as ISimpleAudioVolume;
                                if (vol != null) found.Add(vol);
                                break;
                            }
                        }
                    }
                }
                // forget programs that have gone, so a new program that gets an old number is looked up again
                var gone = new List<uint>();
                foreach (uint k in pidNames.Keys) { if (!seenPids.ContainsKey(k)) gone.Add(k); }
                foreach (uint k in gone) pidNames.Remove(k);
                Error = "";
            } catch (Exception ex) { Error = ex.Message; }
            cache = found; cacheKey = key; cacheAt = now;
            return found;
        }

        // for the log: every program that has a mixer entry right now
        public static string List() {
            var seen = new List<string>();
            IMMDeviceEnumerator en = null; IMMDeviceCollection all = null;
            try {
                en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCo();
                if (en.EnumAudioEndpoints(0, 1, out all) != 0 || all == null) return "no outputs";
                uint n; all.GetCount(out n);
                Guid iid = typeof(IAudioSessionManager2).GUID;
                for (uint i = 0; i < n; i++) {
                    IMMDevice dev; if (all.Item(i, out dev) != 0 || dev == null) continue;
                    object o; if (dev.Activate(ref iid, 23, IntPtr.Zero, out o) != 0 || o == null) continue;
                    IAudioSessionEnumerator sessions;
                    if (((IAudioSessionManager2)o).GetSessionEnumerator(out sessions) != 0 || sessions == null) continue;
                    int count; sessions.GetCount(out count);
                    for (int s = 0; s < count; s++) {
                        IAudioSessionControl2 ctl; if (sessions.GetSession(s, out ctl) != 0 || ctl == null) continue;
                        uint pid; ctl.GetProcessId(out pid);
                        string pname = "pid " + pid;
                        try { if (pid != 0) pname = Process.GetProcessById((int)pid).ProcessName; } catch { }
                        if (!seen.Contains(pname)) seen.Add(pname);
                    }
                }
            } catch (Exception ex) { return "error: " + ex.Message; }
            return string.Join(", ", seen.ToArray());
        }

        // 0..1, or -1 when the player has no mixer entry right now
        public static float Get(string[] names) {
            foreach (var v in Find(names)) { float lv; if (v.GetMasterVolume(out lv) == 0) return lv; }
            return -1f;
        }
        // how many mixer entries were set
        public static int Set(string[] names, float level) {
            level = Math.Max(0f, Math.Min(1f, level));
            int done = 0;
            foreach (var v in Find(names)) { if (v.SetMasterVolume(level, ref ctx) == 0) done++; }
            return done;
        }
        public static int GetMute(string[] names) {
            foreach (var v in Find(names)) { int m; if (v.GetMute(out m) == 0) return m != 0 ? 1 : 0; }
            return -1;
        }
        public static int SetMute(string[] names, bool mute) {
            int done = 0;
            foreach (var v in Find(names)) { if (v.SetMute(mute ? 1 : 0, ref ctx) == 0) done++; }
            return done;
        }
    }
}
