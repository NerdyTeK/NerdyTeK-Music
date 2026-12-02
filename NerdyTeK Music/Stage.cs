// NerdyTeK Music: full screen visuals. Compiled by the app at start (Add-Type), so nothing extra to install.
//   Audio  hears what the PC is playing (Windows "loopback" capture, the same thing a screen recorder uses
//          for sound) and turns it into bands, low notes to high. Read-only: it never changes the sound.
//          If the PC refuses loopback, it falls back to the volume meter; if that fails too, a calm idle motion.
//   Viz    draws the bars / the ring / the glow on its own every frame, so the PowerShell side does no work
//          per frame.
using System;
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
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IntPtr devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice endpoint);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice {
        [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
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
        static volatile float peak = 0f;
        static volatile int gen = 0;
        static volatile bool run = false;
        static int rate = 48000;
        public static volatile string Mode = "off";      // loopback, meter, none, off
        public static volatile string Error = "";
        public static float Peak { get { return peak; } }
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

        static void Loop(int my) {
            IAudioClient client = null;
            IAudioCaptureClient cap = null;
            IAudioMeterInformation meter = null;
            int channels = 2, bits = 32;
            bool isFloat = true;
            float[] fbuf = new float[0];
            short[] sbuf = new short[0];
            try {
                var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCo();
                IMMDevice dev;
                Check(en.GetDefaultAudioEndpoint(0, 1, out dev), "finding the speakers");   // eRender, eMultimedia
                object o;
                Guid iidMeter = typeof(IAudioMeterInformation).GUID;
                if (dev.Activate(ref iidMeter, 23, IntPtr.Zero, out o) == 0) meter = (IAudioMeterInformation)o;
                try {
                    Guid iidClient = typeof(IAudioClient).GUID;
                    Check(dev.Activate(ref iidClient, 23, IntPtr.Zero, out o), "opening the sound");
                    client = (IAudioClient)o;
                    IntPtr fmt;
                    Check(client.GetMixFormat(out fmt), "reading the sound format");
                    try {
                        int tag = Marshal.ReadInt16(fmt, 0) & 0xFFFF;
                        channels = Math.Max(1, (int)Marshal.ReadInt16(fmt, 2));
                        rate = Math.Max(8000, Marshal.ReadInt32(fmt, 4));
                        bits = Marshal.ReadInt16(fmt, 14);
                        if (tag == 0xFFFE) isFloat = Marshal.ReadInt32(fmt, 24) == 3;   // WAVE_FORMAT_EXTENSIBLE: the SubFormat says
                        else isFloat = tag == 3;
                        if (!isFloat && bits != 16) throw new Exception("sound format " + bits + "-bit is not one I can read");
                        // shared mode, loopback, 200 ms buffer
                        Check(client.Initialize(0, 0x00020000, 2000000, 0, fmt, IntPtr.Zero), "listening to the sound");
                    } finally { Marshal.FreeCoTaskMem(fmt); }
                    Guid iidCap = typeof(IAudioCaptureClient).GUID;
                    Check(client.GetService(ref iidCap, out o), "the sound reader");
                    cap = (IAudioCaptureClient)o;
                    Check(client.Start(), "starting");
                    Mode = "loopback";
                } catch (Exception e) {
                    Error = e.Message;
                    cap = null;
                    client = null;
                    Mode = meter != null ? "meter" : "none";
                }
                while (run && my == gen) {
                    if (cap != null) {
                        uint packet;
                        int guard = 0;
                        while (cap.GetNextPacketSize(out packet) == 0 && packet > 0 && guard++ < 64) {
                            IntPtr data; uint frames, flags; ulong p1, p2;
                            if (cap.GetBuffer(out data, out frames, out flags, out p1, out p2) != 0) break;
                            int n = (int)frames * channels;
                            bool silent = (flags & 2) != 0;
                            if (!silent && n > 0) {
                                if (isFloat) { if (fbuf.Length < n) fbuf = new float[n]; Marshal.Copy(data, fbuf, 0, n); }
                                else { if (sbuf.Length < n) sbuf = new short[n]; Marshal.Copy(data, sbuf, 0, n); }
                            }
                            float top = 0f;
                            lock (gate) {
                                for (int i = 0; i < (int)frames; i++) {
                                    float s = 0f;
                                    if (!silent) {
                                        for (int c = 0; c < channels; c++) s += isFloat ? fbuf[i * channels + c] : sbuf[i * channels + c] / 32768f;
                                        s /= channels;
                                    }
                                    ring[head] = s;
                                    head = (head + 1) % N;
                                    float a = Math.Abs(s); if (a > top) top = a;
                                }
                            }
                            if (meter == null) peak = top;
                            cap.ReleaseBuffer(frames);
                        }
                    }
                    if (meter != null) { float p; if (meter.GetPeakValue(out p) == 0) peak = p; }
                    Thread.Sleep(12);
                }
            } catch (Exception e) {
                Error = e.Message;
                if (my == gen) Mode = "none";
            } finally {
                if (client != null) { try { client.Stop(); } catch { } }
                if (my == gen) Mode = "off";
            }
        }

        static readonly float[] re = new float[N];
        static readonly float[] im = new float[N];
        static readonly float[] hann = MakeHann();
        static float[] MakeHann() {
            var w = new float[N];
            for (int i = 0; i < N; i++) w[i] = (float)(0.5 - 0.5 * Math.Cos(2 * Math.PI * i / (N - 1)));
            return w;
        }

        // fills outp with 0..1 per band, low notes on the left. false when there is no real sound to read.
        public static bool Bands(float[] outp) {
            if (Mode != "loopback") return false;
            lock (gate) {
                for (int i = 0; i < N; i++) { re[i] = ring[(head + i) % N] * hann[i]; im[i] = 0f; }
            }
            Fft(re, im);
            int bandsN = outp.Length;
            double lo = 40.0, hi = Math.Min(16000.0, rate / 2.0 - 100);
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
                db += 3.0 * Math.Log(mid / 1000.0, 2);          // high notes are quieter: tilt them up a little
                double val = (db + 62) / 52;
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
        public const int NB = 56;      // bars along the bottom
        public const int NR = 96;      // spokes round the cover
        readonly Canvas bars, ringC;
        readonly FrameworkElement cover;
        readonly DropShadowEffect glow;
        readonly ScaleTransform pulse;
        readonly Rectangle[] rects = new Rectangle[NB];
        readonly Line[] spokes = new Line[NR];
        readonly float[] raw = new float[NB];
        readonly float[] sm = new float[NB];
        readonly float[] seed = new float[NB];
        readonly Stopwatch clock = Stopwatch.StartNew();
        double lastW = -1, lastH = -1;
        bool on = false;
        int mode = 0;
        public bool Playing = true;
        public float Level = 0f;

        public Viz(Canvas bars, Canvas ring, FrameworkElement cover, DropShadowEffect glow, ScaleTransform pulse) {
            this.bars = bars; this.ringC = ring; this.cover = cover; this.glow = glow; this.pulse = pulse;
            var r = new Random(7);
            for (int i = 0; i < NB; i++) {
                seed[i] = (float)r.NextDouble() * 6.28f;
                var rc = new Rectangle(); rc.RadiusX = 3; rc.RadiusY = 3; rc.IsHitTestVisible = false;
                rects[i] = rc; bars.Children.Add(rc);
            }
            for (int i = 0; i < NR; i++) {
                var ln = new Line(); ln.StrokeThickness = 4; ln.StrokeStartLineCap = PenLineCap.Round; ln.StrokeEndLineCap = PenLineCap.Round;
                ln.IsHitTestVisible = false;
                spokes[i] = ln; ringC.Children.Add(ln);
            }
            SetAccent(Colors.OrangeRed);
            SetMode(0);
        }

        // 0 = bars, 1 = ring round the cover, 2 = calm (only the cover's glow moves)
        public void SetMode(int m) {
            mode = m;
            bars.Visibility = m == 0 ? Visibility.Visible : Visibility.Collapsed;
            ringC.Visibility = m == 1 ? Visibility.Visible : Visibility.Collapsed;
        }

        public void SetAccent(Color c) {
            var g = new LinearGradientBrush();
            g.StartPoint = new Point(0, 0); g.EndPoint = new Point(0, 1);
            g.GradientStops.Add(new GradientStop(c, 0));
            g.GradientStops.Add(new GradientStop(Color.FromArgb(70, c.R, c.G, c.B), 1));
            g.Freeze();
            foreach (var r in rects) r.Fill = g;
            var s = new SolidColorBrush(Color.FromArgb(220, c.R, c.G, c.B)); s.Freeze();
            foreach (var l in spokes) l.Stroke = s;
            if (glow != null) glow.Color = c;
        }

        public void Start() { if (on) return; on = true; CompositionTarget.Rendering += Tick; }
        public void Stop() { if (!on) return; on = false; CompositionTarget.Rendering -= Tick; }

        void Tick(object sender, EventArgs e) {
            try { Frame(); } catch { }
        }

        void Frame() {
            double t = clock.Elapsed.TotalSeconds;
            bool real = Audio.Bands(raw);
            if (!real) {
                // no sound to read: move with the volume meter, or a slow calm wave while music plays
                float lvl = Audio.Mode == "meter" ? Audio.Peak : (Playing ? 0.35f : 0f);
                for (int i = 0; i < NB; i++) {
                    double w = 0.5 + 0.5 * Math.Sin(t * (1.3 + (i % 7) * 0.21) + seed[i]);
                    double tilt = 1.0 - 0.5 * i / NB;
                    raw[i] = (float)(lvl * tilt * (0.35 + 0.65 * w));
                }
            }
            if (!Playing && real == false) for (int i = 0; i < NB; i++) raw[i] *= 0.2f;
            float total = 0;
            for (int i = 0; i < NB; i++) {
                float v = raw[i], s = sm[i];
                s += (v - s) * (v > s ? 0.55f : 0.12f);       // jump up quickly, fall slowly
                sm[i] = s; total += s;
            }
            float avgLow = 0; for (int i = 0; i < 10; i++) avgLow += sm[i]; avgLow /= 10;
            Level += ((total / NB) * 0.5f + avgLow * 0.5f - Level) * 0.3f;

            if (glow != null) { glow.BlurRadius = 40 + 90 * Level; glow.Opacity = 0.35 + 0.6 * Level; }
            if (pulse != null) { double z = 1 + 0.035 * avgLow; pulse.ScaleX = z; pulse.ScaleY = z; }

            if (mode == 0) DrawBars();
            else if (mode == 1) DrawRing(t);
        }

        void DrawBars() {
            double W = bars.ActualWidth, H = bars.ActualHeight;
            if (W <= 0 || H <= 0) return;
            double slot = W / NB, bw = Math.Max(2, slot * 0.62);
            if (W != lastW || H != lastH) {
                lastW = W; lastH = H;
                for (int i = 0; i < NB; i++) { rects[i].Width = bw; Canvas.SetLeft(rects[i], i * slot + (slot - bw) / 2); }
            }
            for (int i = 0; i < NB; i++) {
                double h = Math.Max(3, sm[i] * H);
                rects[i].Height = h;
                Canvas.SetTop(rects[i], H - h);
            }
        }

        void DrawRing(double t) {
            if (cover.ActualWidth <= 0) return;
            Point c;
            try { c = cover.TranslatePoint(new Point(cover.ActualWidth / 2, cover.ActualHeight / 2), ringC); } catch { return; }
            double r0 = Math.Max(cover.ActualWidth, cover.ActualHeight) * 0.5 * 1.18 + 10;
            double turn = t * 0.08;
            for (int i = 0; i < NR; i++) {
                // mirrored, so low notes sit at the top and bottom and the ring is symmetrical
                int half = NR / 2;
                int k = i < half ? i : NR - 1 - i;
                int b = (int)((double)k / half * (NB - 1));
                double v = sm[b];
                double a = turn + 2 * Math.PI * i / NR - Math.PI / 2;
                double len = 6 + v * Math.Min(170, r0 * 0.9);
                double ca = Math.Cos(a), sa = Math.Sin(a);
                var ln = spokes[i];
                ln.X1 = c.X + ca * r0; ln.Y1 = c.Y + sa * r0;
                ln.X2 = c.X + ca * (r0 + len); ln.Y2 = c.Y + sa * (r0 + len);
            }
        }
    }
}
