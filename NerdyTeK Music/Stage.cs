// NerdyTeK Music: full screen visuals. Compiled by the app at start (Add-Type), so nothing extra to install.
//   Audio  hears what the PC is playing (Windows "loopback" capture, the same thing a screen recorder uses
//          for sound) and turns it into bands, low notes to high. Read-only: it never changes the sound.
//          It listens to whichever speakers/headphones the music is actually coming out of, and moves to
//          another one by itself when the sound moves there. If a player hides its sound from capture, the
//          bars follow the volume meter instead; if even that fails, a calm motion.
//   Viz    draws everything that moves every frame on its own (bars and their caps, the ring, the floating
//          dust, the glow, the cover's beat, the background's breathing, the progress line), so the
//          PowerShell side does no work per frame and the motion stays smooth.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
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
                try { cap = Open(devs[cur], cur); Mode = "loopback"; }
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
                        if (ms - quietSince > 1500) {
                            if (ms - lastScan > 10000) { lastScan = ms; try { devs = Devices(new MMDeviceEnumerator2().Get()); } catch { } }
                            int best = -1; float bestP = 0.02f;
                            for (int i = 0; i < devs.Count; i++) { float p = MeterOf(devs[i]); if (p > bestP) { bestP = p; best = i; } }
                            int curIdx = cap != null ? cap.Index : -1;
                            if (best >= 0 && best != curIdx) {
                                Close(cap); cap = null;
                                try { cap = Open(devs[best], best); Mode = "loopback"; Error = ""; quietSince = ms; }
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
        public static bool Bands(float[] outp) {
            if (Mode != "loopback") return false;
            if (heard < 0.0005f && peak > 0.01f) return false;     // the player hides its sound from capture
            lock (gate) {
                for (int i = 0; i < N; i++) { re[i] = ring[(head + i) % N] * hann[i]; im[i] = 0f; }
            }
            Fft(re, im);
            int bandsN = outp.Length;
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

    public class Viz {
        public const int NB = 64;      // bars along the bottom
        public const int NR = 120;     // spokes round the cover
        public const int ND = 46;      // specks of floating dust
        readonly Canvas bars, ringC, dustC;
        readonly FrameworkElement cover, bg;
        readonly DropShadowEffect glow;
        readonly ScaleTransform pulse;
        readonly Rectangle[] rects = new Rectangle[NB];
        readonly Rectangle[] caps = new Rectangle[NB];
        readonly Line[] spokes = new Line[NR];
        readonly Ellipse[] dust = new Ellipse[ND];
        readonly double[] dx = new double[ND], dy = new double[ND], dv = new double[ND], ds = new double[ND], dph = new double[ND];
        readonly float[] raw = new float[NB];
        readonly float[] sm = new float[NB];
        readonly float[] capY = new float[NB];
        readonly float[] seed = new float[NB];
        readonly Stopwatch clock = Stopwatch.StartNew();
        readonly Random rnd = new Random(11);
        double lastW = -1, lastH = -1, lastT = 0;
        bool on = false;
        int mode = 0;
        float beat = 0f, avgLowSlow = 0f, wake = 0f;
        public bool Playing = true;
        public float Level = 0f;
        public float Intensity = 1f;       // the "how lively" setting: 0.5 calm .. 1.5 wild

        // the progress line, drawn every frame from the last known position so it glides
        FrameworkElement prog; double progMax = 0, progPos = 0, progLen = 0, progAt = 0; bool progRun = false;

        public Viz(Canvas bars, Canvas ring, Canvas dustCanvas, FrameworkElement cover, FrameworkElement background,
                   DropShadowEffect glow, ScaleTransform pulse) {
            this.bars = bars; this.ringC = ring; this.dustC = dustCanvas; this.cover = cover; this.bg = background;
            this.glow = glow; this.pulse = pulse;
            for (int i = 0; i < NB; i++) {
                seed[i] = (float)rnd.NextDouble() * 6.28f;
                var rc = new Rectangle(); rc.RadiusX = 3; rc.RadiusY = 3; rc.IsHitTestVisible = false;
                rects[i] = rc; bars.Children.Add(rc);
                var cp = new Rectangle(); cp.Height = 3; cp.RadiusX = 1.5; cp.RadiusY = 1.5; cp.IsHitTestVisible = false;
                caps[i] = cp; bars.Children.Add(cp);
            }
            for (int i = 0; i < NR; i++) {
                var ln = new Line(); ln.StrokeThickness = 3.5; ln.StrokeStartLineCap = PenLineCap.Round; ln.StrokeEndLineCap = PenLineCap.Round;
                ln.IsHitTestVisible = false;
                spokes[i] = ln; ringC.Children.Add(ln);
            }
            for (int i = 0; i < ND; i++) {
                var e = new Ellipse(); e.IsHitTestVisible = false;
                dust[i] = e; dustC.Children.Add(e);
                dx[i] = -1;
            }
            SetAccent(Colors.OrangeRed);
            SetMode(0);
        }

        // 0 = bars, 1 = ring round the cover, 2 = calm (only the glow, the dust and the cover's beat move)
        public void SetMode(int m) {
            mode = m;
            bars.Visibility = m == 0 ? Visibility.Visible : Visibility.Collapsed;
            ringC.Visibility = m == 1 ? Visibility.Visible : Visibility.Collapsed;
        }

        public void SetAccent(Color c) {
            var g = new LinearGradientBrush();
            g.StartPoint = new Point(0, 0); g.EndPoint = new Point(0, 1);
            g.GradientStops.Add(new GradientStop(c, 0));
            g.GradientStops.Add(new GradientStop(Color.FromArgb(40, c.R, c.G, c.B), 1));
            g.Freeze();
            foreach (var r in rects) r.Fill = g;
            var cb = new SolidColorBrush(Color.FromArgb(235, Lift(c.R), Lift(c.G), Lift(c.B))); cb.Freeze();
            foreach (var r in caps) r.Fill = cb;
            var s = new SolidColorBrush(Color.FromArgb(225, c.R, c.G, c.B)); s.Freeze();
            foreach (var l in spokes) l.Stroke = s;
            var d = new RadialGradientBrush();
            d.GradientStops.Add(new GradientStop(Color.FromArgb(255, Lift(c.R), Lift(c.G), Lift(c.B)), 0));
            d.GradientStops.Add(new GradientStop(Color.FromArgb(0, c.R, c.G, c.B), 1));
            d.Freeze();
            foreach (var e in dust) e.Fill = d;
            if (glow != null) glow.Color = c;
        }
        static byte Lift(byte v) { return (byte)Math.Min(255, v + (255 - v) / 2); }

        public void AttachProgress(FrameworkElement bar, double maxWidth) { prog = bar; progMax = maxWidth; }
        // where the song is now; the line runs on by itself between calls while it plays
        public void SetProgress(double pos, double len, bool running) {
            progPos = pos; progLen = len; progRun = running; progAt = clock.Elapsed.TotalSeconds;
        }

        public void Start() { if (on) return; on = true; CompositionTarget.Rendering += Tick; }
        public void Stop() { if (!on) return; on = false; CompositionTarget.Rendering -= Tick; }

        void Tick(object sender, EventArgs e) {
            try { Frame(); } catch { }
        }

        void Frame() {
            double t = clock.Elapsed.TotalSeconds;
            double dt = Math.Max(0.001, Math.Min(0.1, t - lastT)); lastT = t;
            double k60 = dt * 60;                          // the same feel at 60 or 144 frames a second
            bool real = Audio.Bands(raw);
            if (!real) {
                // no sound to read: move with the volume meter, or a slow calm wave while music plays
                float lvl = Audio.Peak > 0.001f ? Math.Min(1f, Audio.Peak * 1.6f) : (Playing ? 0.3f : 0f);
                for (int i = 0; i < NB; i++) {
                    double w = 0.5 + 0.5 * Math.Sin(t * (1.6 + (i % 9) * 0.23) + seed[i]);
                    double w2 = 0.5 + 0.5 * Math.Sin(t * 0.7 + i * 0.35);
                    double tilt = 1.0 - 0.45 * i / NB;
                    raw[i] = (float)(lvl * tilt * (0.25 + 0.5 * w + 0.25 * w2));
                }
            }
            // waking up: everything grows in over the first second instead of jumping
            wake = Math.Min(1f, wake + (float)(dt * 1.2));
            float gain = Intensity * wake * (Playing ? 1f : 0.25f);
            float total = 0;
            for (int i = 0; i < NB; i++) {
                float v = Math.Min(1f, raw[i] * gain), s = sm[i];
                float up = (float)(1 - Math.Pow(1 - 0.55, k60)), down = (float)(1 - Math.Pow(1 - 0.10, k60));
                s += (v - s) * (v > s ? up : down);              // jump up quickly, fall gently
                sm[i] = s; total += s;
                // the little caps ride on top and fall back slowly
                if (s > capY[i]) capY[i] = s; else capY[i] = Math.Max(s, capY[i] - (float)(dt * 0.35));
            }
            float avgLow = 0; for (int i = 0; i < 8; i++) avgLow += sm[i]; avgLow /= 8;
            avgLowSlow += (avgLow - avgLowSlow) * (float)Math.Min(1, dt * 2.5);
            float kick = Math.Max(0, avgLow - avgLowSlow - 0.04f) * 3f;   // a sudden rise in the bass = a beat
            beat = Math.Max(beat - (float)(dt * 3.0), Math.Min(1f, kick));
            Level += ((total / NB) * 0.5f + avgLow * 0.5f - Level) * (float)Math.Min(1, dt * 8);

            if (glow != null) { glow.BlurRadius = 45 + 110 * Level + 40 * beat; glow.Opacity = 0.3 + 0.55 * Level + 0.15 * beat; }
            if (pulse != null) { double z = 1 + 0.025 * avgLow + 0.03 * beat; pulse.ScaleX = z; pulse.ScaleY = z; }
            if (bg != null) bg.Opacity = 0.5 + 0.18 * Level + 0.1 * beat;

            if (mode == 0) DrawBars();
            else if (mode == 1) DrawRing(t);
            DrawDust(t, dt);
            DrawProgress(t);
        }

        void DrawBars() {
            double W = bars.ActualWidth, H = bars.ActualHeight;
            if (W <= 0 || H <= 0) return;
            double slot = W / NB, bw = Math.Max(2, slot * 0.6);
            if (W != lastW || H != lastH) {
                lastW = W; lastH = H;
                for (int i = 0; i < NB; i++) {
                    rects[i].Width = bw; caps[i].Width = bw;
                    double x = i * slot + (slot - bw) / 2;
                    Canvas.SetLeft(rects[i], x); Canvas.SetLeft(caps[i], x);
                }
            }
            for (int i = 0; i < NB; i++) {
                double h = sm[i] * H;
                if (h < 1.5) { rects[i].Visibility = Visibility.Hidden; }
                else {
                    rects[i].Visibility = Visibility.Visible;
                    rects[i].Height = h;
                    Canvas.SetTop(rects[i], H - h);
                }
                double cy = capY[i] * H;
                if (cy < 4) caps[i].Visibility = Visibility.Hidden;
                else { caps[i].Visibility = Visibility.Visible; Canvas.SetTop(caps[i], H - cy - 6); }
            }
        }

        void DrawRing(double t) {
            if (cover.ActualWidth <= 0) return;
            Point c;
            try { c = cover.TranslatePoint(new Point(cover.ActualWidth / 2, cover.ActualHeight / 2), ringC); } catch { return; }
            double r0 = Math.Max(cover.ActualWidth, cover.ActualHeight) * 0.5 * 1.16 + 12 + 10 * beat;
            double turn = t * 0.06;
            int half = NR / 2;
            for (int i = 0; i < NR; i++) {
                // mirrored, so the low notes sit at the top and bottom and the ring is symmetrical
                int k = i < half ? i : NR - 1 - i;
                int b = (int)((double)k / half * (NB - 1));
                double v = sm[b];
                double a = turn + 2 * Math.PI * i / NR - Math.PI / 2;
                double len = 4 + v * Math.Min(190, r0 * 0.95);
                double ca = Math.Cos(a), sa = Math.Sin(a);
                var ln = spokes[i];
                ln.X1 = c.X + ca * r0; ln.Y1 = c.Y + sa * r0;
                ln.X2 = c.X + ca * (r0 + len); ln.Y2 = c.Y + sa * (r0 + len);
                ln.Opacity = 0.35 + 0.65 * v;
            }
        }

        // soft specks drifting up, faster and brighter when the music is loud
        void DrawDust(double t, double dt) {
            double W = dustC.ActualWidth, H = dustC.ActualHeight;
            if (W <= 0 || H <= 0) return;
            for (int i = 0; i < ND; i++) {
                var e = dust[i];
                if (dx[i] < 0 || dy[i] < -40) {
                    bool first = dx[i] < 0;                       // the first time: anywhere; after that: from below
                    dx[i] = rnd.NextDouble() * W;
                    dy[i] = first ? rnd.NextDouble() * H : H + rnd.NextDouble() * 60;
                    dv[i] = 12 + rnd.NextDouble() * 28;
                    ds[i] = 3 + rnd.NextDouble() * 9;
                    dph[i] = rnd.NextDouble() * 6.28;
                    e.Width = ds[i]; e.Height = ds[i];
                }
                double speed = dv[i] * (0.4 + 1.6 * Level + 1.5 * beat) * (Playing ? 1 : 0.3);
                dy[i] -= speed * dt;
                double sway = Math.Sin(t * 0.6 + dph[i]) * 18;
                Canvas.SetLeft(e, dx[i] + sway);
                Canvas.SetTop(e, dy[i]);
                double fadeEdge = Math.Min(1, Math.Min(dy[i] / 120.0, (H - dy[i]) / 120.0));
                e.Opacity = Math.Max(0, fadeEdge) * (0.15 + 0.5 * Level + 0.3 * beat) * wake;
            }
        }

        void DrawProgress(double t) {
            if (prog == null) return;
            if (progLen <= 0) { prog.Width = 0; return; }
            double p = progPos + (progRun ? t - progAt : 0);
            double f = Math.Max(0, Math.Min(1, p / progLen));
            prog.Width = progMax * f;
        }
    }
}
