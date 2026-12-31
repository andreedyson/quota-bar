using System.Globalization;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

enum Source { Manual, Codex, Claude, Antigravity }
record Limit(string Period, int Left, DateTimeOffset? Reset)
{
    [System.Text.Json.Serialization.JsonIgnore]
    public bool Expired => Reset <= DateTimeOffset.Now;
    public string Countdown(DateTimeOffset now)
    {
        if (Reset is not { } end) return "Tanpa jadwal";
        var t = end - now;
        if (t <= TimeSpan.Zero) return "Cek kuota baru";
        string duration = t.Days > 0 ? $"{t.Days} hari {t.Hours} jam" :
            t.Hours > 0 ? $"{t.Hours} jam {t.Minutes} mnt" : $"{Math.Ceiling(t.TotalMinutes)} mnt";
        return $"Reset {duration}";
    }
}
record Provider(string Name, Source Source, Limit[] Limits, DateTimeOffset? Updated, bool Alerts)
{
    [System.Text.Json.Serialization.JsonIgnore]
    public int? Available => Limits.Length == 0 || Limits.Any(l => l.Expired) ? null : Limits.Min(l => l.Left);
    public bool WarnFor(Provider next) => Alerts && Available is int old && next.Available is int current &&
        (old > 20 && current <= 20 || old > 10 && current <= 10);
}

static class Usage
{
    static int Percent(double value) => value is >= 0 and <= 100
        ? (int)Math.Round(value, MidpointRounding.AwayFromZero) : throw new FormatException();

    public static int Manual(string input)
    {
        var m = Regex.Match(input.Trim().ToLowerInvariant(),
            @"^(\d+(?:[.,]\d+)?)\s*%?\s*(used|terpakai|remaining|left|tersisa)?$");
        if (!m.Success) throw new FormatException();
        double n = double.Parse(m.Groups[1].Value.Replace(',', '.'), CultureInfo.InvariantCulture);
        return Percent(m.Groups[2].Value is "used" or "terpakai" ? 100 - n : n);
    }

    public static Limit[] Parse(Source source, string json, DateTimeOffset now)
    {
        var root = JsonNode.Parse(json);
        var limits = new List<Limit>();
        if (source == Source.Codex)
        {
            var result = root?["result"];
            var legacy = result?["rateLimits"];
            var rates = result?["rateLimitsByLimitId"]?["codex"] ?? legacy;
            var plan = (rates?["planType"] ?? legacy?["planType"])?.ToString().ToLowerInvariant();
            bool weeklyOnly = plan is "prolite" or "pro" or "promax" or "pro_100" or "pro_200" or "pro_500" or "business_premium";
            foreach (string key in new[] { "primary", "secondary" })
            {
                if (rates?[key] is not { } item) continue;
                if ((int?)item["windowDurationMins"] is not int mins || mins <= 0 || (weeklyOnly && mins == 300)) continue;
                string label = mins switch { 300 => "5 jam", 1440 => "Harian", 10080 => "Mingguan", _ => $"{mins} mnt" };
                limits.Add(new(label, Percent(100 - item["usedPercent"]!.GetValue<double>()),
                    item["resetsAt"] is { } unix ? DateTimeOffset.FromUnixTimeSeconds(unix.GetValue<long>()) : null));
            }
        }
        if (source == Source.Antigravity)
        {
            var groups = root?["command"]?["data"]?["groups"]?.AsArray();
            var group = groups?.FirstOrDefault(g => g?["name"]?.ToString().Contains("gemini", StringComparison.OrdinalIgnoreCase) == true);
            foreach (var item in group?["buckets"]?.AsArray() ?? new JsonArray())
            {
                string? window = (string?)item?["window"];
                if (window is not ("5h" or "weekly")) continue;
                limits.Add(new(window == "5h" ? "5 jam" : "Mingguan",
                    Percent(100 * ((double?)item?["remaining_fraction"] ?? 0)), (DateTimeOffset?)item?["reset_time"]));
            }
        }
        if (source == Source.Claude)
        {
            foreach (var line in (root?["result"]?.ToString() ?? "").Split('\n'))
            {
                var m = Regex.Match(line.Trim(), @"^Current (session|week \(all models\)):\s*(\d+(?:\.\d+)?)% used\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
                if (!m.Success) continue;
                bool shortTerm = m.Groups[1].Value.Equals("session", StringComparison.OrdinalIgnoreCase);
                var duration = Regex.Match(line, @"\bof\s+(\d+(?:\.\d+)?)\s*([a-z]+)\b", RegexOptions.IgnoreCase);
                if (shortTerm && duration.Success &&
                    (double.Parse(duration.Groups[1].Value, CultureInfo.InvariantCulture) != 5 ||
                     duration.Groups[2].Value.ToLowerInvariant() is not ("h" or "hr" or "hrs" or "hour" or "hours"))) continue;
                double used = double.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture);
                if (used > 100 || limits.Any(l => l.Period == (shortTerm ? "5 jam" : "Mingguan"))) continue;
                limits.Add(new(shortTerm ? "5 jam" : "Mingguan",
                    Percent(100 - used),
                    ClaudeReset(line, now, shortTerm ? 5 : 168)));
            }
        }
        return limits.Count > 0 ? limits.ToArray() : throw new FormatException();
    }

    static DateTimeOffset? ClaudeReset(string line, DateTimeOffset now, int maxHours)
    {
        var m = Regex.Match(line.Trim(), @"resets (.+?) at (\S+) \(([^)]+)\)$");
        if (!m.Success || !TimeZoneInfo.TryFindSystemTimeZoneById(m.Groups[3].Value, out var zone)) return null;
        int year = TimeZoneInfo.ConvertTime(now, zone).Year;
        bool explicitYear = Regex.IsMatch(m.Groups[1].Value, @"\b\d{4}$");
        for (int y = year; y <= year + (explicitYear ? 0 : 1); y++)
        {
            string date = explicitYear ? m.Groups[1].Value : $"{m.Groups[1]} {y}";
            if (!DateTime.TryParse($"{date} {m.Groups[2]}", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var local) || zone.IsInvalidTime(local)) continue;
            var end = new DateTimeOffset(local, zone.GetUtcOffset(local));
            if (end > now && end <= now.AddHours(maxHours).AddMinutes(1)) return end;
        }
        return null;
    }
}
