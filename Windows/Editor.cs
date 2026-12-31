using System.Globalization;

sealed class Editor : Form
{
    public Provider? Result { get; private set; }
    readonly ComboBox source = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    readonly ComboBox name = new() { MaxLength = 36 };
    readonly ComboBox period = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    readonly TextBox left = new() { PlaceholderText = "Misalnya 61% atau 39% used" };
    readonly DateTimePicker reset = new() { ShowCheckBox = true, Format = DateTimePickerFormat.Custom,
        CustomFormat = "dd MMM yyyy   HH:mm" };
    readonly CheckBox alerts = new() { Text = "Beri tahu saat sisa 20% dan 10%", Checked = true };
    readonly Label error = new();
    static readonly string[] names = ["Manual", "Codex", "Claude Code", "Antigravity"];

    public Editor(Provider? original, Palette theme)
    {
        Font = new Font("Segoe UI", 10);
        AutoScaleMode = AutoScaleMode.Dpi;
        AutoScaleDimensions = new SizeF(96, 96);
        Text = original == null ? "Tambah layanan" : "Edit layanan";
        StartPosition = FormStartPosition.CenterParent;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = ShowInTaskbar = false;
        ClientSize = new(370, 444);
        theme.Apply(this);
        HandleCreated += (_, _) => theme.Apply(this);
        foreach (Control field in new Control[] { name, source, period, left })
        {
            field.BackColor = theme.Surface;
            field.ForeColor = theme.Ink;
            if (field is ComboBox box) box.FlatStyle = FlatStyle.Flat;
        }
        reset.CalendarMonthBackground = theme.Surface;
        reset.CalendarForeColor = theme.Ink;

        void Add(Control c, int y, int h = 28, int x = 22, int w = 326)
        {
            c.SetBounds(x, y, w, h);
            Controls.Add(c);
        }
        Add(new Label { Text = "Sumber kuota" }, 15, 21);
        Add(source, 38);
        Add(new Label { Text = "Nama layanan" }, 76, 21);
        Add(name, 99);
        Add(new Label { Text = "Periode" }, 137, 21);
        Add(period, 160);
        Add(new Label { Text = "Sisa kuota (%)" }, 198, 21);
        Add(left, 221);
        Add(new Label { Text = "Waktu reset lokal (opsional)" }, 259, 21);
        Add(reset, 282);
        Add(alerts, 318);
        Add(error, 350, 35);
        var save = new Button { Text = "Simpan" };
        var cancel = new Button { Text = "Batal", DialogResult = DialogResult.Cancel };
        Add(save, 391, 35, 245, 103);
        Add(cancel, 391, 35, 139, 98);
        theme.Style(save, true);
        theme.Style(cancel);
        AcceptButton = save;
        CancelButton = cancel;
        if (original != null)
        {
            var remove = new Button { Text = "Hapus" };
            theme.Style(remove);
            remove.ForeColor = theme.Danger;
            Add(remove, 391, 35, 22, 92);
            remove.Click += (_, _) => {
                if (MessageBox.Show(this, $"Hapus {original.Name}?", "QuotaBar", MessageBoxButtons.YesNo,
                    MessageBoxIcon.Question) == DialogResult.Yes) DialogResult = DialogResult.OK;
            };
        }
        name.Items.AddRange(["Codex", "Claude Code", "Antigravity", "Cursor", "GitHub Copilot", "Gemini CLI"]);
        source.Items.AddRange(["Manual", "Codex • otomatis", "Claude Code • otomatis", "Antigravity • otomatis"]);
        period.Items.AddRange(["5 jam", "Mingguan", "Harian", "Bulanan"]);
        period.SelectedIndex = 0;
        name.SelectedIndexChanged += (_, _) => period.SelectedIndex = name.SelectedIndex switch { 3 or 4 => 3, 5 => 2, _ => 0 };
        source.SelectedIndexChanged += (_, _) => {
            bool manual = source.SelectedIndex == 0;
            period.Enabled = left.Enabled = reset.Enabled = manual;
            error.ForeColor = theme.Muted;
            error.Text = manual ? "" : "Gunakan akun yang sudah masuk di CLI Windows.";
            if (!manual) name.Text = names[source.SelectedIndex];
        };
        source.SelectedIndex = (int)(original?.Source ?? Source.Manual);
        reset.Value = DateTime.Today.AddHours(DateTime.Now.Hour + 5);
        reset.Checked = false;
        if (original != null)
        {
            name.Text = original.Name;
            alerts.Checked = original.Alerts;
            if (original.Limits.FirstOrDefault() is { } limit)
            {
                period.SelectedItem = limit.Period;
                left.Text = limit.Left.ToString();
                if (limit.Reset is { } end) { reset.Value = end.LocalDateTime; reset.Checked = true; }
            }
        }
        save.Click += (_, _) => {
            error.ForeColor = theme.Danger;
            if (string.IsNullOrWhiteSpace(name.Text)) { error.Text = "Isi nama layanan."; return; }
            var mode = (Source)source.SelectedIndex;
            bool same = original?.Source == mode;
            Limit[] limits = same ? original!.Limits : [];
            DateTimeOffset? updated = same ? original!.Updated : null;
            if (mode == Source.Manual)
            {
                int value;
                try { value = Usage.Manual(left.Text); }
                catch (FormatException) { error.Text = "Masukkan persentase 0 sampai 100."; return; }
                if (reset.Checked && reset.Value <= DateTime.Now)
                { error.Text = "Pilih waktu reset mendatang atau hapus centang."; return; }
                limits = [new(period.Text, value, reset.Checked ? new DateTimeOffset(reset.Value) : null)];
                updated = DateTimeOffset.Now;
            }
            Result = new(name.Text.Trim(), mode, limits, updated, alerts.Checked);
            DialogResult = DialogResult.OK;
        };
    }
}
