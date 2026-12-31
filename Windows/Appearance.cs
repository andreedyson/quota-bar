using System.Runtime.InteropServices;
using System.Drawing.Drawing2D;

sealed class Palette(bool dark)
{
    public bool Dark => dark;
    Color Tone(int night, int day) => Color.FromArgb((dark ? night : day) | unchecked((int)0xff000000));
    public Color Canvas => Tone(0x11151C, 0xF1F4F8);
    public Color Surface => Tone(0x1C222C, 0xFFFFFF);
    public Color Hover => Tone(0x242D39, 0xF8FBFF);
    public Color Ink => Tone(0xF4F7FA, 0x162331);
    public Color Muted => Tone(0xACB9C9, 0x536477);
    public Color Track => Tone(0x35404F, 0xDFE6EE);
    public Color Accent => Tone(0x62DEC0, 0x006E60);
    public Color Danger => Tone(0xFF888B, 0xB32635);
    public Color Warning => Tone(0xFFC369, 0x975100);

    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    public void Apply(Form form)
    {
        if (form.IsHandleCreated)
        {
            int enabled = dark ? 1 : 0;
            if (DwmSetWindowAttribute(form.Handle, 20, ref enabled, sizeof(int)) != 0)
                DwmSetWindowAttribute(form.Handle, 19, ref enabled, sizeof(int));
        }
        form.BackColor = Canvas;
        form.ForeColor = Ink;
    }

    public void Style(Button button, bool primary = false)
    {
        button.FlatStyle = FlatStyle.Flat;
        button.FlatAppearance.BorderSize = primary ? 0 : 1;
        button.FlatAppearance.BorderColor = Track;
        button.BackColor = primary ? Accent : Surface;
        button.ForeColor = primary ? (Dark ? Canvas : Surface) : Ink;
        button.Cursor = Cursors.Hand;
    }
}

static class Logos
{
    static readonly Dictionary<string, Image> cache = new();

    public static Image? For(Source source, string name, bool dark)
    {
        string id = source == Source.Manual ? name.ToLowerInvariant() : source.ToString().ToLowerInvariant();
        string? logo = id switch
        {
            _ when id.Contains("codex") => "codex",
            _ when id.Contains("claude") => "claude",
            _ when id.Contains("antigravity") => "antigravity",
            _ when id.Contains("gemini") => "gemini",
            _ when id.Contains("cursor") => "cursor",
            _ when id.Contains("github copilot") => "githubcopilot",
            _ when id.Contains("chatgpt") || id.Contains("openai") => "openai",
            _ => null
        };
        if (logo == null) return null;
        if (logo is "cursor" or "githubcopilot" or "openai") logo += dark ? "-dark" : "-light";
        if (cache.TryGetValue(logo, out var image)) return image;
        using var stream = typeof(Logos).Assembly.GetManifestResourceStream($"QuotaBar.Logos.{logo}.png");
        if (stream == null) return null;
        using var original = Image.FromStream(stream);
        return cache[logo] = new Bitmap(original, 96, 96);
    }
}

sealed class QuotaRow : Button
{
    readonly Provider provider;
    readonly string status;
    readonly Palette theme;
    readonly bool stale;
    readonly bool syncing;
    bool hovered;

    // One title line, one line per limit, plus a line only for sync errors.
    public int LogicalHeight => 38 + 23 * provider.Limits.Length + (stale ? 23 : 0);

    public QuotaRow(Provider item, string state, Palette palette, bool failed, bool loading)
    {
        provider = item;
        status = state;
        theme = palette;
        stale = failed;
        syncing = loading;
        AccessibleName = item.Name + ", " + state + ", " + string.Join(", ",
            item.Limits.Select(l => l.Period + (l.Expired ? " cek ulang" : $" sisa {l.Left}%")));
        FlatStyle = FlatStyle.Flat;
        Cursor = Cursors.Hand;
        Dock = DockStyle.Top;
        DoubleBuffered = true;
    }

    protected override void OnMouseEnter(EventArgs e) { hovered = true; base.OnMouseEnter(e); Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { hovered = false; base.OnMouseLeave(e); Invalidate(); }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        int D(int n) => LogicalToDeviceUnits(n);
        int w = Width;
        g.Clear(hovered ? theme.Hover : theme.Canvas);
        using var edge = new Pen(theme.Track);
        g.DrawLine(edge, D(4), Height-1, w-D(4), Height-1);
        if (Focused && ShowFocusCues)
            ControlPaint.DrawFocusRectangle(g, new Rectangle(1, 1, w-2, Height-2), theme.Ink, theme.Canvas);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using var bold = new Font(Font, FontStyle.Bold);
        using var small = new Font("Segoe UI", 9);
        void Write(string text, int x, int y, int width, Color color, Font face, bool right = false)
            => TextRenderer.DrawText(g, text, face, new Rectangle(x, D(y), width, D(22)), color,
                TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine |
                TextFormatFlags.VerticalCenter | (right ? TextFormatFlags.Right : TextFormatFlags.Left));
        if (Logos.For(provider.Source, provider.Name, theme.Dark) is { } icon)
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawImage(icon, new Rectangle(D(5), D(7), D(19), D(19)));
        }
        else
        {
            using var brush = new SolidBrush(theme.Accent);
            g.FillEllipse(brush, D(10), D(12), D(9), D(9));
        }
        Write(provider.Name, D(28), 5, w-D(162), theme.Ink, bold);
        string source = provider.Source == Source.Manual ? "Manual" : "Otomatis";
        string stamp = provider.Updated?.ToLocalTime().ToString("HH:mm") ?? "";
        string detail = syncing ? status : stamp == "" ? source : $"{source} · {stamp}";
        Write(detail + "  ›", w-D(134), 5, D(131), theme.Muted, small, true);
        int y = 29;
        if (stale)
        {
            Write(status, D(2), y, w-D(4), theme.Warning, small);
            y += 23;
        }
        var now = DateTimeOffset.Now;
        foreach (var l in provider.Limits)
        {
            var color = l.Expired || stale ? theme.Muted : l.Left <= 10 ? theme.Danger :
                l.Left <= 20 ? theme.Warning : provider.Source switch
                {
                    Source.Claude => theme.Dark ? Color.LightSalmon : Color.Sienna,
                    Source.Antigravity => theme.Dark ? Color.FromArgb(150, 161, 255) : Color.SlateBlue,
                    _ => theme.Accent
                };
            Write(l.Period, D(2), y, D(71), theme.Muted, small);
            Write(l.Expired ? "—" : $"{l.Left}%", D(73), y, D(49), theme.Ink, bold, true);
            int start = D(131), end = w-D(150);
            Write(stale ? "Data terakhir" : l.Countdown(now), end+D(6), y, D(141), theme.Muted, small, true);
            if (end > start)
            {
                using var pen = new Pen(theme.Track, D(5)) { StartCap = LineCap.Round, EndCap = LineCap.Round };
                g.DrawLine(pen, start, D(y+11), end, D(y+11));
                pen.Color = color;
                if (!l.Expired && l.Left > 0)
                    g.DrawLine(pen, start, D(y+11), start+(end-start)*l.Left/100f, D(y+11));
            }
            y += 23;
        }
    }
}
