using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        bool isFirstInstance;
        using (var instance = new Mutex(true, @"Local\MonochromeWin11.LeftTaskbarWidget", out isFirstInstance))
        {
            if (!isFirstInstance)
                return;

            Native.SetProcessDpiAwarenessContext(new IntPtr(-4));
            using (var widget = new Widget())
                Application.Run();
        }
    }
}

internal sealed class Widget : NativeWindow, IDisposable
{
    private const int Popup = unchecked((int)0x80000000);
    private const int Topmost = 0x00000008;
    private const int MouseTransparent = 0x00000020;
    private const int ToolWindow = 0x00000080;
    private const int Layered = 0x00080000;
    private const int NoActivate = 0x08000000;
    private const int WmNcHitTest = 0x0084;
    private const int WmMouseActivate = 0x0021;
    private const int WmEndSession = 0x0016;
    private const int HtTransparent = -1;
    private const int MaNoActivate = 3;
    private const uint ShowWithoutActivation = 0x0053; // SHOWWINDOW | NOACTIVATE | NOMOVE | NOSIZE
    private const float BaseWidth = 264;
    private const float BaseHeight = 51;
    private static readonly DateTime UnixEpoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);
    private static readonly string ThemePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MonochromeWin11");
    private static readonly string WeatherPath = Path.Combine(ThemePath, "Weather", "weather-cache.json");
    private static readonly string StatusPath = Path.Combine(ThemePath, "LeftTaskbarWidget", "status.json");
    private static readonly string DiagnosticsPath = Path.Combine(
        ThemePath, "LeftTaskbarWidget", "diagnostics.enabled");
    private static readonly TimeSpan WeatherMaxAge = TimeSpan.FromHours(2);
    private readonly JavaScriptSerializer json = new JavaScriptSerializer();
    private readonly Stopwatch clock = Stopwatch.StartNew();
    private readonly System.Windows.Forms.Timer timer;
    private readonly int processId;
    private long nextCpuSample;
    private long nextWeatherRead;
    private ulong previousTotal;
    private ulong previousIdle;
    private int? cpuPercent;
    private DateTime? cpuUpdatedUtc;
    private DateTime? weatherReadUtc;
    private WeatherSample weather;
    private bool lastWeatherFresh;
    private bool visible;
    private bool startupStatusWritten;
    private Rectangle bounds;

    internal Widget()
    {
        using (Process process = Process.GetCurrentProcess())
            processId = process.Id;

        CreateHandle(new CreateParams
        {
            Caption = "Monochrome Weather and CPU",
            Style = Popup,
            ExStyle = Topmost | MouseTransparent | ToolWindow | Layered | NoActivate,
            Width = 1,
            Height = 1
        });

        Sample();
        timer = new System.Windows.Forms.Timer { Interval = 500 };
        timer.Tick += delegate { Sample(); };
        timer.Start();
    }

    protected override void WndProc(ref Message message)
    {
        switch (message.Msg)
        {
            case WmNcHitTest:
                message.Result = new IntPtr(HtTransparent);
                return;
            case WmMouseActivate:
                message.Result = new IntPtr(MaNoActivate);
                return;
            case WmEndSession:
                if (message.WParam != IntPtr.Zero)
                    Application.ExitThread();
                break;
        }

        base.WndProc(ref message);
    }

    public void Dispose()
    {
        timer.Dispose();
        DestroyHandle();
    }

    private void Sample()
    {
        long elapsed = clock.ElapsedMilliseconds;
        DateTime now = DateTime.UtcNow;
        int? previousPercent = cpuPercent;
        WeatherSample previousWeather = weather;
        bool cpuRead = elapsed >= nextCpuSample;
        bool weatherRead = elapsed >= nextWeatherRead;

        if (cpuRead)
        {
            ReadCpu(now);
            nextCpuSample = elapsed + 2000;
        }

        if (weatherRead)
        {
            ReadWeather(now);
            nextWeatherRead = elapsed + 15000;
        }

        bool freshWeather = weather != null && now - weather.ObservedUtc <= WeatherMaxAge;
        bool dataChanged = cpuPercent != previousPercent || freshWeather != lastWeatherFresh ||
            (previousWeather != null && weather != null &&
             (previousWeather.temperature != weather.temperature || previousWeather.code != weather.code ||
              previousWeather.daylight != weather.daylight));
        lastWeatherFresh = freshWeather;
        bool wasVisible = visible;
        Rectangle currentBounds;
        float scale;

        if (!TaskbarPlacement(out currentBounds, out scale))
        {
            if (visible)
                Native.ShowWindow(Handle, 0);
            visible = false;
        }
        else if (dataChanged || !visible || currentBounds != bounds)
        {
            if (DrawLayer(currentBounds, scale, freshWeather))
            {
                bounds = currentBounds;
                if (!visible)
                    visible = Native.SetWindowPos(Handle, new IntPtr(-1), 0, 0, 0, 0, ShowWithoutActivation);
            }
        }

        if ((cpuRead || weatherRead || wasVisible != visible) &&
            (!startupStatusWritten || File.Exists(DiagnosticsPath)))
            WriteStatus(freshWeather);
    }

    private void ReadCpu(DateTime now)
    {
        Native.FileTime idleTime;
        Native.FileTime kernelTime;
        Native.FileTime userTime;
        if (!Native.GetSystemTimes(out idleTime, out kernelTime, out userTime))
            return;

        ulong idle = idleTime.Ticks;
        ulong total = kernelTime.Ticks + userTime.Ticks;
        if (previousTotal > 0 && total > previousTotal && idle >= previousIdle)
        {
            double idlePercent = 100.0 * (idle - previousIdle) / (total - previousTotal);
            cpuPercent = Math.Max(0, Math.Min(100, (int)Math.Round(100.0 - idlePercent)));
            cpuUpdatedUtc = now;
        }

        previousIdle = idle;
        previousTotal = total;
    }

    private void ReadWeather(DateTime now)
    {
        try
        {
            using (var stream = new FileStream(WeatherPath, FileMode.Open, FileAccess.Read,
                FileShare.ReadWrite | FileShare.Delete))
            using (var reader = new StreamReader(stream))
            {
                WeatherSample sample = json.Deserialize<WeatherSample>(reader.ReadToEnd());
                weatherReadUtc = now;
                if (sample != null && sample.locationKey == "55.80,37.60" &&
                    sample.observed > 0 && sample.observed <= (now.AddMinutes(15) - UnixEpoch).TotalSeconds &&
                    !Double.IsNaN(sample.temperature) && sample.temperature >= -100 && sample.temperature <= 70)
                    weather = sample;
            }
        }
        catch (IOException) { } // Keep the previous sample while the scheduler replaces the cache.
        catch (UnauthorizedAccessException) { }
        catch (ArgumentException) { }
        catch (InvalidOperationException) { }
        catch (OverflowException) { }
    }

    private bool TaskbarPlacement(out Rectangle target, out float scale)
    {
        target = Rectangle.Empty;
        scale = 1;
        IntPtr taskbar = Native.FindWindow("Shell_TrayWnd", null);
        if (taskbar == IntPtr.Zero || !Native.IsWindowVisible(taskbar))
            return false;

        Native.Rect tray;
        if (!Native.GetWindowRect(taskbar, out tray))
            return false;

        var monitor = new Native.MonitorInfo { Size = (uint)Marshal.SizeOf(typeof(Native.MonitorInfo)) };
        if (!Native.GetMonitorInfo(Native.MonitorFromWindow(taskbar, 2), ref monitor))
            return false;

        Native.Rect screen = monitor.Monitor;
        uint dpi = Native.GetDpiForWindow(taskbar);
        scale = dpi > 0 ? dpi / 120f : 1;
        int width = (int)Math.Round(BaseWidth * scale);
        int height = (int)Math.Round(BaseHeight * scale);
        int left = screen.Left + (int)Math.Round(16 * scale);
        int bottom = Math.Min(tray.Bottom, screen.Bottom) - (int)Math.Round(5 * scale);
        if (Math.Abs(tray.Bottom - screen.Bottom) > 2 || tray.Right - tray.Left < width * 3 ||
            bottom - height < tray.Top || IsFullScreen(taskbar, screen))
            return false;

        target = new Rectangle(left, bottom - height, width, height);
        return true;
    }

    private static bool IsFullScreen(IntPtr taskbar, Native.Rect screen)
    {
        IntPtr foreground = Native.GetForegroundWindow();
        if (foreground == IntPtr.Zero || foreground == taskbar || foreground == Native.GetShellWindow())
            return false;

        Native.Rect frame;
        if (Native.DwmGetWindowAttribute(foreground, 9, out frame,
            Marshal.SizeOf(typeof(Native.Rect))) != 0)
            return false;

        return frame.Left <= screen.Left + 2 && frame.Right >= screen.Right - 2 &&
            frame.Top <= screen.Top + 2 && frame.Bottom >= screen.Bottom - 2;
    }

    private bool DrawLayer(Rectangle target, float scale, bool freshWeather)
    {
        IntPtr dc = Native.CreateCompatibleDC(IntPtr.Zero);
        if (dc == IntPtr.Zero)
            return false;

        IntPtr dib = IntPtr.Zero;
        IntPtr previousBitmap = IntPtr.Zero;
        try
        {
            var bitmapInfo = new Native.BitmapInfoHeader
            {
                Size = (uint)Marshal.SizeOf(typeof(Native.BitmapInfoHeader)),
                Width = target.Width,
                Height = -target.Height,
                Planes = 1,
                BitCount = 32
            };
            IntPtr pixels;
            dib = Native.CreateDIBSection(dc, ref bitmapInfo, 0, out pixels, IntPtr.Zero, 0);
            if (dib == IntPtr.Zero)
                return false;

            using (var bitmap = new Bitmap(target.Width, target.Height, target.Width * 4,
                PixelFormat.Format32bppPArgb, pixels))
            using (Graphics graphics = Graphics.FromImage(bitmap))
            {
                graphics.Clear(Color.Transparent);
                graphics.ScaleTransform(scale, scale);
                DrawPanel(graphics, freshWeather);
            }

            previousBitmap = Native.SelectObject(dc, dib);
            if (previousBitmap == IntPtr.Zero || previousBitmap == new IntPtr(-1))
                return false;

            var position = new Native.Point { X = target.X, Y = target.Y };
            var size = new Native.Point { X = target.Width, Y = target.Height };
            var source = new Native.Point();
            var blend = new Native.Blend { Opacity = 255, AlphaFormat = 1 };
            return Native.UpdateLayeredWindow(Handle, IntPtr.Zero, ref position, ref size, dc,
                ref source, 0, ref blend, 2);
        }
        finally
        {
            if (previousBitmap != IntPtr.Zero && previousBitmap != new IntPtr(-1))
                Native.SelectObject(dc, previousBitmap);
            if (dib != IntPtr.Zero)
                Native.DeleteObject(dib);
            Native.DeleteDC(dc);
        }
    }

    private void DrawPanel(Graphics graphics, bool freshWeather)
    {
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        graphics.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        var panel = new RectangleF(0.5f, 0.5f, BaseWidth - 1, BaseHeight - 1);
        using (var shape = RoundedRect(panel, 14))
        using (var background = new LinearGradientBrush(panel, Gray(47), Gray(31), LinearGradientMode.Vertical))
        using (var edge = new Pen(Gray(102)))
        using (var divider = new Pen(Gray(82)))
        {
            graphics.FillPath(background, shape);
            graphics.DrawPath(edge, shape);
            graphics.DrawLine(divider, 149, 12, 149, 38);
        }

        using (var regular = new Font("Segoe UI", 15, FontStyle.Regular, GraphicsUnit.Pixel))
        using (var medium = new Font("Segoe UI Semibold", 16, FontStyle.Regular, GraphicsUnit.Pixel))
        using (var textStyle = new StringFormat(StringFormat.GenericTypographic))
        {
            string temperature = freshWeather
                ? Math.Round(weather.temperature).ToString(CultureInfo.InvariantCulture).Replace('-', '\u2212') + "\u00b0"
                : "\u2014";
            string percentage = cpuPercent.HasValue
                ? cpuPercent.Value.ToString(CultureInfo.InvariantCulture) + "%" : "\u2014";

            DrawWeatherIcon(graphics, freshWeather ? weather.code : -1, freshWeather && weather.daylight);
            DrawText(graphics, "Москва", regular, 48, 16, 212, textStyle);
            DrawText(graphics, "ЦП", regular, 160, 15, 170, textStyle);
            textStyle.Alignment = StringAlignment.Far;
            DrawText(graphics, temperature, medium, 136, 15, 244, textStyle);
            DrawText(graphics, percentage, medium, 249, 14, 239, textStyle);
        }

        DrawBar(graphics, 88, 85);
        if (cpuPercent.GetValueOrDefault() > 0)
            DrawBar(graphics, 88 * cpuPercent.Value / 100f, 208);
    }

    private static void DrawText(Graphics graphics, string text, Font font, float x, float y,
        int shade, StringFormat format)
    {
        using (var brush = new SolidBrush(Gray(shade)))
            graphics.DrawString(text, font, brush, new PointF(x, y), format);
    }

    private static void DrawBar(Graphics graphics, float width, int shade)
    {
        using (var shape = RoundedRect(new RectangleF(160, 34, width, 5), Math.Min(2, width / 2)))
        using (var brush = new SolidBrush(Gray(shade)))
            graphics.FillPath(brush, shape);
    }

    private static void DrawWeatherIcon(Graphics graphics, int code, bool daylight)
    {
        GraphicsState original = graphics.Save();
        graphics.TranslateTransform(14, 16);
        using (var outline = new Pen(Gray(code < 0 ? 135 : 217), 1.8f))
        {
            outline.LineJoin = LineJoin.Round;
            outline.StartCap = LineCap.Round;
            outline.EndCap = LineCap.Round;
            if (code == 0)
            {
                if (daylight)
                {
                    graphics.DrawEllipse(outline, 5, 5, 10, 10);
                    graphics.DrawLine(outline, 10, 1, 10, 2);
                    graphics.DrawLine(outline, 10, 18, 10, 19);
                    graphics.DrawLine(outline, 1, 10, 2, 10);
                    graphics.DrawLine(outline, 18, 10, 19, 10);
                }
                else
                {
                    using (var path = new GraphicsPath())
                    {
                        path.AddBezier(16, 15, 10, 17, 5, 10, 9, 3);
                        path.AddBezier(9, 3, -3, 7, 4, 23, 16, 15);
                        path.CloseFigure();
                        graphics.DrawPath(outline, path);
                    }
                }
            }
            else
            {
                bool precipitation = code >= 51;
                if (precipitation)
                    graphics.TranslateTransform(0, -3);
                graphics.DrawPolygon(outline, new Point[]
                {
                    new Point(0, 14), new Point(3, 10), new Point(6, 10), new Point(9, 5),
                    new Point(14, 5), new Point(18, 9), new Point(21, 10), new Point(24, 13),
                    new Point(22, 17), new Point(2, 17)
                });
                if (precipitation)
                {
                    bool snow = code >= 71 && code <= 77 || code == 85 || code == 86;
                    for (int x = 7; x <= 17; x += 5)
                    {
                        if (snow)
                            graphics.DrawEllipse(outline, x, 21, 0.7f, 0.7f);
                        else
                            graphics.DrawLine(outline, x, 20, x - 1, 22);
                    }
                }
            }
        }

        graphics.Restore(original);
    }

    private static GraphicsPath RoundedRect(RectangleF rect, float radius)
    {
        var path = new GraphicsPath();
        float diameter = radius * 2;
        path.AddArc(rect.Left, rect.Top, diameter, diameter, 180, 90);
        path.AddArc(rect.Right - diameter, rect.Top, diameter, diameter, 270, 90);
        path.AddArc(rect.Right - diameter, rect.Bottom - diameter, diameter, diameter, 0, 90);
        path.AddArc(rect.Left, rect.Bottom - diameter, diameter, diameter, 90, 90);
        path.CloseFigure();
        return path;
    }

    private static Color Gray(int shade)
    {
        return Color.FromArgb(shade, shade, shade);
    }

    private void WriteStatus(bool freshWeather)
    {
        string stagingPath = StatusPath + ".tmp";
        try
        {
            File.WriteAllText(stagingPath, json.Serialize(new
            {
                Pid = processId,
                Hwnd = Handle.ToInt64(),
                CpuPercent = cpuPercent,
                CpuUpdatedUtc = FormatUtc(cpuUpdatedUtc),
                WeatherReadUtc = FormatUtc(weatherReadUtc),
                WeatherObservedUtc = FormatUtc(weather == null ? (DateTime?)null : weather.ObservedUtc),
                WeatherFresh = freshWeather,
                Temperature = freshWeather ? (double?)weather.temperature : null,
                WeatherCode = freshWeather ? (int?)weather.code : null,
                Visible = visible,
                X = bounds.X,
                Y = bounds.Y,
                Width = bounds.Width,
                Height = bounds.Height
            }));
            if (File.Exists(StatusPath))
                File.Replace(stagingPath, StatusPath, null);
            else
                File.Move(stagingPath, StatusPath);
            startupStatusWritten = cpuPercent.HasValue;
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static string FormatUtc(DateTime? time)
    {
        return time.HasValue ? time.Value.ToString("o", CultureInfo.InvariantCulture) : null;
    }

    private sealed class WeatherSample
    {
        public WeatherSample() { }

        public string locationKey { get; set; }
        public double temperature { get; set; }
        public int code { get; set; }
        public bool daylight { get; set; }
        public long observed { get; set; }

        internal DateTime ObservedUtc { get { return UnixEpoch.AddSeconds(observed); } }
    }
}

internal static class Native
{
    [StructLayout(LayoutKind.Sequential)]
    internal struct FileTime
    {
        internal uint Low;
        internal uint High;
        internal ulong Ticks { get { return ((ulong)High << 32) | Low; } }
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct Rect
    {
        internal int Left;
        internal int Top;
        internal int Right;
        internal int Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct Point
    {
        internal int X;
        internal int Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct MonitorInfo
    {
        internal uint Size;
        internal Rect Monitor;
        internal Rect Work;
        internal uint Flags;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct BitmapInfoHeader
    {
        internal uint Size;
        internal int Width;
        internal int Height;
        internal ushort Planes;
        internal ushort BitCount;
        internal uint Compression;
        internal uint SizeImage;
        internal int XPelsPerMeter;
        internal int YPelsPerMeter;
        internal uint ColorUsed;
        internal uint ImportantColors;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    internal struct Blend
    {
        internal byte Operation;
        internal byte Flags;
        internal byte Opacity;
        internal byte AlphaFormat;
    }

    [DllImport("kernel32.dll")]
    internal static extern bool GetSystemTimes(out FileTime idle, out FileTime kernel, out FileTime user);

    [DllImport("user32.dll")]
    internal static extern bool SetProcessDpiAwarenessContext(IntPtr value);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    internal static extern IntPtr FindWindow(string className, string windowName);

    [DllImport("user32.dll")]
    internal static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    internal static extern IntPtr GetShellWindow();

    [DllImport("user32.dll")]
    internal static extern bool IsWindowVisible(IntPtr window);

    [DllImport("user32.dll")]
    internal static extern bool GetWindowRect(IntPtr window, out Rect bounds);

    [DllImport("user32.dll")]
    internal static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    internal static extern bool GetMonitorInfo(IntPtr monitor, ref MonitorInfo info);

    [DllImport("user32.dll")]
    internal static extern uint GetDpiForWindow(IntPtr window);

    [DllImport("user32.dll")]
    internal static extern bool ShowWindow(IntPtr window, int command);

    [DllImport("user32.dll")]
    internal static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width,
        int height, uint flags);

    [DllImport("dwmapi.dll")]
    internal static extern int DwmGetWindowAttribute(IntPtr window, uint attribute, out Rect value, int size);

    [DllImport("gdi32.dll")]
    internal static extern IntPtr CreateCompatibleDC(IntPtr dc);

    [DllImport("gdi32.dll")]
    internal static extern bool DeleteDC(IntPtr dc);

    [DllImport("gdi32.dll")]
    internal static extern IntPtr CreateDIBSection(IntPtr dc, ref BitmapInfoHeader header, uint usage,
        out IntPtr pixels, IntPtr section, uint offset);

    [DllImport("gdi32.dll")]
    internal static extern IntPtr SelectObject(IntPtr dc, IntPtr handle);

    [DllImport("gdi32.dll")]
    internal static extern bool DeleteObject(IntPtr handle);

    [DllImport("user32.dll", SetLastError = true)]
    internal static extern bool UpdateLayeredWindow(IntPtr window, IntPtr screen, ref Point position,
        ref Point size, IntPtr sourceDc, ref Point source, uint colorKey, ref Blend blend, uint flags);
}
