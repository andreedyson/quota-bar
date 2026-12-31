using System.Text.Json;

sealed class Dashboard : Form
{
    static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "QuotaBar");
    static readonly string FileName = Path.Combine(Folder, "quota.json");
    static readonly string ThemeFile = Path.Combine(Folder, "theme.txt");
    Palette theme;
    readonly Button mode = new() { Dock = DockStyle.Right, Width = 34 };
    readonly Button add = new() { Text = "\uE710", AccessibleName = "Tambah layanan", Dock = DockStyle.Right, Width = 34 };
    readonly ToolTip hints = new();
    readonly ContextMenuStrip menu = new();
    readonly SavedUsage saved;
    List<Provider> items => saved.Items;
    bool discovering;
    DateTimeOffset lastDiscovery;
    readonly Dictionary<Provider, string> errors = new(ReferenceEqualityComparer.Instance);
    readonly HashSet<Provider> busy = new(ReferenceEqualityComparer.Instance);
    readonly CancellationTokenSource stop = new();
    readonly NotifyIcon tray;
    readonly Panel list = new() { Dock = DockStyle.Fill, AutoScroll = true };
    readonly Label summary = new() { Dock = DockStyle.Top, AutoEllipsis = true };
    readonly Button refresh = new() { Text = "\uE72C", AccessibleName = "Perbarui", Dock = DockStyle.Right, Width = 34 };
    readonly System.Windows.Forms.Timer timer = new() { Interval = 30000 };
    DateTimeOffset lastSync;
    bool quitting;

    public Dashboard(bool smoke = false)
    {
        saved = smoke || !File.Exists(FileName) ? new([], []) : SavedUsage.Load(File.ReadAllText(FileName));
        Font = new Font("Segoe UI", 10);
        Text = "QuotaBar";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        theme = new(smoke || !File.Exists(ThemeFile) || File.ReadAllText(ThemeFile) != "light");
        HandleCreated += (_, _) => theme.Apply(this);
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoScaleDimensions = new SizeF(96, 96);
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new(438, 330);
        MinimumSize = new(380, 300);
        Padding = new(10, 8, 10, 8);
        var title = new Label { Text = "Sisa kuota", Font = new Font("Segoe UI", 12, FontStyle.Bold),
            Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft };
        var header = new Panel { Dock = DockStyle.Top, Height = 32 };
        add.Font = refresh.Font = mode.Font = new Font("Segoe MDL2 Assets", 11);
        hints.SetToolTip(refresh, "Perbarui");
        hints.SetToolTip(add, "Tambah layanan");
        header.Controls.AddRange([title, mode, refresh, add]);
        mode.Click += (_, _) => {
            theme = new(!theme.Dark);
            StyleWindow();
            Render();
            try
            {
                Directory.CreateDirectory(Folder);
                File.WriteAllText(ThemeFile, theme.Dark ? "dark" : "light");
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                MessageBox.Show(this, "Tema hanya berlaku sampai aplikasi ditutup.", Text);
            }
        };
        summary.Height = 28;
        summary.TextAlign = ContentAlignment.MiddleLeft;
        refresh.Click += (_, _) => RefreshAll();
        add.Click += (_, _) => Edit(null);
        Controls.AddRange([list, summary, header]);
        StyleWindow();
        menu.Items.Add("Buka QuotaBar", null, (_, _) => Open());
        menu.Items.Add("Perbarui", null, (_, _) => RefreshAll());
        menu.Items.Add("Keluar", null, (_, _) => { quitting = true; Close(); });
        tray = new NotifyIcon { Icon = Icon, Text = Text, ContextMenuStrip = menu, Visible = !smoke };
        tray.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) Open(); };
        timer.Tick += (_, _) => {
            if (DateTimeOffset.Now - lastSync >= TimeSpan.FromMinutes(Visible ? 1 : 5))
                RefreshAll(DateTimeOffset.Now - lastDiscovery >= TimeSpan.FromMinutes(5));
            else Render();
        };
        Shown += (_, _) => {
            if (smoke)
            {
                foreach (bool dark in new[] { false, true })
                {
                    theme = new(dark);
                    StyleWindow();
                    foreach (string name in new[] { "Codex", "Claude", "Cursor", "ChatGPT", "Antigravity", "GitHub Copilot", "Gemini" })
                        if (Logos.For(Source.Manual, name, dark) == null) throw new InvalidDataException(name);
                }
                void Capture(string name)
                {
                    Render();
                    Update();
                    using var bitmap = new Bitmap(ClientSize.Width, ClientSize.Height);
                    using var full = new Bitmap(Width, Height);
                    DrawToBitmap(full, new Rectangle(Point.Empty, Size));
                    using (var graphics = Graphics.FromImage(bitmap))
                        graphics.DrawImageUnscaled(full, Left - PointToScreen(Point.Empty).X, Top - PointToScreen(Point.Empty).Y);
                    bitmap.Save($"windows-{name}.png", System.Drawing.Imaging.ImageFormat.Png);
                }
                Capture("empty");
                var now = DateTimeOffset.Now;
                items.Add(new("Codex", Source.Codex, [new("Mingguan", 52, now.AddHours(135))], now, true));
                items.Add(new("Claude Code", Source.Claude, [new("5 jam", 61, now.AddMinutes(58)), new("Mingguan", 44, now.AddHours(76))], now, true));
                items.Add(new("Antigravity", Source.Antigravity, [new("5 jam", 100, now.AddHours(5)), new("Mingguan", 83, now.AddDays(5))], now, true));
                Capture("connected");
                using var editor = new Editor(items[0], theme);
                editor.Show(this);
                editor.Close();
                Update();
                quitting = true;
                Close();
                return;
            }
            timer.Start();
            RefreshAll();
        };
        FormClosing += (_, e) => {
            if (!quitting && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                Hide();
                tray.ShowBalloonTip(2500, Text, "Masih aktif di dekat jam. Klik kanan ikon untuk keluar.", ToolTipIcon.Info);
            }
        };
        FormClosed += (_, _) => {
            timer.Dispose();
            stop.Cancel();
            tray.Dispose();
            hints.Dispose();
            menu.Dispose();
        };
    }

    void StyleWindow()
    {
        theme.Apply(this);
        theme.Style(add);
        theme.Style(refresh);
        theme.Style(mode);
        mode.Text = theme.Dark ? "\uE706" : "\uE708";
        add.FlatAppearance.BorderSize = mode.FlatAppearance.BorderSize = refresh.FlatAppearance.BorderSize = 0;
        add.BackColor = mode.BackColor = refresh.BackColor = theme.Canvas;
        mode.AccessibleName = theme.Dark ? "Gunakan tema terang" : "Gunakan tema gelap";
        hints.SetToolTip(mode, mode.AccessibleName);
        summary.ForeColor = theme.Muted;
        menu.BackColor = theme.Surface;
        menu.ForeColor = theme.Ink;
        menu.ShowImageMargin = false;
        menu.RenderMode = ToolStripRenderMode.System;
    }

    void Open()
    {
        Show();
        WindowState = FormWindowState.Normal;
        Activate();
        Render();
    }

    void Render()
    {
        var best = items.Where(p => p.Available != null && !errors.ContainsKey(p)).MaxBy(p => p.Available);
        string headline = items.Count == 0 ? (discovering ? "Memeriksa akun…" : "Belum ada layanan terhubung") :
            best == null ? "Belum ada data terbaru" : best.Available == 0 ?
            "Kuota terpantau habis" : $"Sisa terbanyak · {best.Name}   {best.Available}%";
        summary.Text = headline;
        tray.Text = "QuotaBar · " + headline[..Math.Min(100, headline.Length)];
        refresh.Enabled = !discovering && busy.Count == 0;
        var offset = list.AutoScrollPosition;
        list.SuspendLayout();
        list.AutoScrollPosition = Point.Empty;
        while (list.Controls.Count > 0)
        {
            hints.SetToolTip(list.Controls[0], null);
            list.Controls[0].Dispose();
        }
        if (items.Count == 0)
        {
            var welcome = new Label { Text = discovering ? "Mencari kuota dari akun yang sudah masuk…" :
                "Codex, Claude Code, dan Antigravity\n\nMasuk lewat CLI Windows, lalu klik Perbarui.\nUntuk mengisi kuota manual, klik ikon +.",
                Dock = DockStyle.Fill, BackColor = theme.Surface, TextAlign = ContentAlignment.MiddleCenter };
            welcome.Paint += (_, e) => {
                int size = LogicalToDeviceUnits(35), step = LogicalToDeviceUnits(54);
                int top = welcome.Height / 2 - LogicalToDeviceUnits(100);
                if (top < 0) return;
                foreach (var source in new[] { Source.Codex, Source.Claude, Source.Antigravity })
                    if (Logos.For(source, "", theme.Dark) is { } icon)
                        e.Graphics.DrawImage(icon, (welcome.Width-size)/2 + ((int)source-2)*step, top, size, size);
            };
            if (!discovering)
            {
                var retry = new Button { Text = "Perbarui", AutoSize = false, Width = LogicalToDeviceUnits(108), Height = LogicalToDeviceUnits(31) };
                theme.Style(retry, true);
                retry.Click += (_, _) => RefreshAll();
                welcome.Controls.Add(retry);
                welcome.Resize += (_, _) => {
                    retry.Left = (welcome.Width-retry.Width)/2;
                    retry.Top = Math.Min(welcome.Height-retry.Height, welcome.Height/2 + LogicalToDeviceUnits(53));
                };
            }
            list.Controls.Add(welcome);
        }
        foreach (var p in items.AsEnumerable().Reverse())
        {
            string stamp = p.Updated?.ToLocalTime().ToString("dd MMM HH:mm") ?? "";
            string status = busy.Contains(p) ? "Memperbarui…" : errors.TryGetValue(p, out var reason) ?
                reason + (stamp == "" ? "" : $" · {stamp}") : $"Diperbarui {stamp}";
            var card = new QuotaRow(p, status, theme, errors.ContainsKey(p), busy.Contains(p));
            card.Height = LogicalToDeviceUnits(card.LogicalHeight);
            hints.SetToolTip(card, $"{p.Name} · {status}");
            card.Click += (_, _) => Edit(p);
            list.Controls.Add(card);
        }
        list.ResumeLayout(true);
        list.AutoScrollPosition = new(0, -offset.Y);
    }

    void Edit(Provider? p)
    {
        int i = p == null ? items.Count : items.FindIndex(x => ReferenceEquals(x, p));
        if (i < 0) return;
        using var editor = new Editor(p, theme);
        if (editor.ShowDialog(this) != DialogResult.OK) return;
        // A refresh can replace a reading while the modal editor is open.
        // Only the editor can change the order of the list.
        if (p != null) p = items[i];
        if (p != null)
        {
            items.RemoveAt(i);
            errors.Remove(p);
            if (p.Source != Source.Manual && editor.Result?.Source != p.Source)
                saved.Removed.Add(p.Source);
        }
        if (editor.Result is { } next)
        {
            if (p != null && next.Source != Source.Manual && next.Source == p.Source)
                next = next with { Limits = p.Limits, Updated = p.Updated };
            saved.Removed.Remove(next.Source);
            items.Insert(i, next);
            if (p?.Source == Source.Manual && next.Source == Source.Manual && p.WarnFor(next)) Alert(next);
            if (next.Source != Source.Manual) Fetch(next);
        }
        Save();
        Render();
    }

    void Save()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(FileName + ".tmp", JsonSerializer.Serialize(saved));
            File.Move(FileName + ".tmp", FileName, true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            tray.ShowBalloonTip(5000, Text, "Gagal menyimpan perubahan di " + Folder, ToolTipIcon.Error);
        }
    }

    void Alert(Provider p) => tray.ShowBalloonTip(5000, p.Name, $"Sisa kuota {p.Available}%.", ToolTipIcon.Warning);

    async void RefreshAll(bool scan = true)
    {
        lastSync = DateTimeOffset.Now;
        foreach (var p in items.ToArray()) if (p.Source != Source.Manual) Fetch(p);
        if (!scan || discovering) { Render(); return; }
        lastDiscovery = lastSync;
        discovering = true;
        Render();
        try
        {
            var found = await saved.Discover((source, token) => Task.Run(() => Sync.Read(source, token)), stop.Token);
            if (stop.IsCancellationRequested) return;
            // The user may have added a service while a CLI was running.
            var additions = found.Where(p => saved.Missing(p.Source)).ToArray();
            if (additions.Length > 0)
            {
                items.AddRange(additions);
                Save();
            }
        }
        catch (OperationCanceledException) when (stop.IsCancellationRequested) { }
        finally
        {
            discovering = false;
            if (!stop.IsCancellationRequested) Render();
        }
    }

    async void Fetch(Provider p)
    {
        if (!busy.Add(p)) return;
        Limit[]? limits = null;
        string? error = null;
        try { limits = await Task.Run(() => Sync.Read(p.Source, stop.Token)); }
        catch (FileNotFoundException) { error = "CLI tidak ditemukan"; }
        catch (OperationCanceledException) { error = "Waktu tunggu habis"; }
        catch (Exception) { error = "Gagal sinkron · cek login CLI"; }
        busy.Remove(p);
        int i = items.FindIndex(x => ReferenceEquals(x, p));
        if (i < 0 || stop.IsCancellationRequested) return;
        if (limits == null) errors[p] = error!;
        else
        {
            errors.Remove(p);
            var next = p with { Limits = limits, Updated = DateTimeOffset.Now };
            if (p.WarnFor(next)) Alert(next);
            items[i] = next;
            Save();
        }
        Render();
    }

    [STAThread]
    static int Main(string[] args)
    {
        using var mutex = new Mutex(true, @"Local\QuotaBar.Windows", out bool first);
        if (!first) { MessageBox.Show("Buka QuotaBar dari ikon di dekat jam.", "QuotaBar"); return 1; }
        ApplicationConfiguration.Initialize();
        try { Application.Run(new Dashboard(args.Contains("--smoke"))); }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException)
        {
            MessageBox.Show("Data tidak bisa dibaca. Periksa " + FileName, "QuotaBar");
            return 1;
        }
        return 0;
    }
}
