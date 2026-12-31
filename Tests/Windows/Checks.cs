using System.Text.Json;

void Check(bool result, string name)
{
    if (!result) throw new Exception(name);
    Console.WriteLine("PASS " + name);
}

var now = DateTimeOffset.Parse("2026-12-31T22:00:00+07:00");
Check(Usage.Manual("39% used") == 61 && Usage.Manual("39%") == 39 && Usage.Manual("19,5% terpakai") == 81, "manual entry");
foreach (var input in new[] { "-1", "101% used", "xyz", "" })
{
    try { Usage.Manual(input); throw new Exception("Invalid input accepted"); }
    catch (FormatException) { }
}
Check(Usage.Parse(Source.Codex, """
    {"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":10080,"resetsAt":1797500000}}}}
    """, now).Single() == new Limit("Mingguan", 95, DateTimeOffset.FromUnixTimeSeconds(1797500000)), "weekly only");
var claude = Usage.Parse(Source.Claude, """
    {"result":"Current session: 52% used · resets Jan 1 at 12am (Asia/Jakarta)\nCurrent week (all models): 19% used"}
    """, now);
Check(claude[0] == new Limit("5 jam", 48, now.AddHours(2)) && claude[1].Left == 81, "Claude Jakarta year rollover");
var agy = Usage.Parse(Source.Antigravity, """
    {"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.208,"reset_time":"2026-12-20T01:31:22Z"},{"window":"5h"}]}]}}}
    """, now);
Check(agy[0].Left == 21 && agy[0].Reset.HasValue && agy[1].Left == 0, "Gemini group");
Provider Reading(int left) => new("AI", Source.Manual, [new("5 jam", 85, null), new("Mingguan", left, null)], now, true);
Check(Reading(90).Available == 85 && Reading(21).WarnFor(Reading(20)) && !Reading(20).WarnFor(Reading(17))
    && Reading(11).WarnFor(Reading(10)), "binding limit and alert crossings");
var expired = Reading(10) with { Limits = [new("5 jam", 10, DateTimeOffset.Now.AddMinutes(-1))] };
Check(expired.Available == null && expired.Limits[0].Countdown(DateTimeOffset.Now) == "Cek kuota baru", "expired readings");
Check(JsonSerializer.Deserialize<Provider>(JsonSerializer.Serialize(Reading(73)))?.Available == 73, "save and reopen");

foreach (string plan in new[] { "prolite", "pro", "promax", "business_premium", "plus" })
{
    var data = new { result = new {
        rateLimits = new { planType = plan, primary = new { windowDurationMins = 300, usedPercent = 99 } },
        rateLimitsByLimitId = new { codex = new {
            primary = new { windowDurationMins = 300, usedPercent = 5, resetsAt = 1797500000 },
            secondary = new { windowDurationMins = 10080, usedPercent = 35 }
        }}
    }};
    var result = Usage.Parse(Source.Codex, JsonSerializer.Serialize(data), now);
    Check(result.Last() == new Limit("Mingguan", 65, null)
        && (plan == "plus" ? result.Length == 2 && result[0].Left == 95 : result.Length == 1), plan + " quota windows");
}
Check(Usage.Parse(Source.Codex, """
    {"result":{"rateLimits":{"primary":{"usedPercent":80,"windowDurationMins":null,"resetsAt":1797500000},
    "secondary":{"usedPercent":5,"windowDurationMins":1440}}}}
    """, now).Single() == new Limit("Harian", 95, null), "daily limit and missing duration");
Check(Usage.Parse(Source.Claude, """
    {"result":"Current week (all models): 19% used · resets Jan 2, 2027 at 12pm (Asia/Jakarta)"}
    """, now).Single().Reset == now.AddHours(38), "Claude explicit year");
Check(Usage.Parse(Source.Antigravity, """
    {"command":{"data":{"groups":[{"name":"Claude and GPT","buckets":[{"window":"5h"}]},
    {"name":"Gemini","buckets":[{"window":"weekly","remaining_fraction":0.5}]}]}}}
    """, now).Single() == new Limit("Mingguan", 50, null), "no cross-group countdown");

Limit[] ClaudeReading(string session) => Usage.Parse(Source.Claude, JsonSerializer.Serialize(new {
    result = session + "\nCurrent week (all models): 19% used · resets Jan 2, 2027 at 12pm (Asia/Jakarta)"
}), now);
foreach (var line in new[] { "", "Current session: Unlimited · 20% used elsewhere",
    "Current session: 10% used · 1h of 8h", "Current session: 120% used" })
    Check(ClaudeReading(line).Single() == new Limit("Mingguan", 81, now.AddHours(38)), "Claude weekly only " + line);
Check(ClaudeReading("  Current session: 10% used · 3h of 5h · resets Jan 1 at 12am (Asia/Jakarta)")[0]
    == new Limit("5 jam", 90, now.AddHours(2)), "Claude active five-hour allowance");
Check(ClaudeReading("Current session: 10% used · resets Jan 1 at 4am (Asia/Jakarta)")[0]
    == new Limit("5 jam", 90, null), "Claude rejects six-hour countdown");

var saved = SavedUsage.Load("[]");
Task<Limit[]> Sample(Source source, CancellationToken _) =>
    Task.FromResult(new[] { new Limit("Mingguan", 52, null) });
var none = await saved.Discover((_, _) => throw new FileNotFoundException(), default);
Check(none.Length == 0, "no installed tools");
var all = await saved.Discover(Sample, default);
Check(all.Length == 3 && all.Select(p => p.Source).Distinct().Count() == 3, "all three signed in");
saved.Items.Add(all[0]);
saved.Removed.Add(Source.Claude);
var reopened = SavedUsage.Load(JsonSerializer.Serialize(saved));
Check((await reopened.Discover(Sample, default)).Single().Source == Source.Antigravity, "skip existing and removed after restart");
Check((await saved.Discover((_, _) => throw new FormatException(), default)).Length == 0, "signed out");
Check(SavedUsage.Load(JsonSerializer.Serialize(all)).Items.Count == 3, "preserve legacy quota.json");
if (args.Contains("--live"))
{
    var live = await new SavedUsage([], []).Discover(Sync.Read, default);
    foreach (var p in live) Console.WriteLine($"{p.Name}: {string.Join(", ", p.Limits.Select(l => l.Period))}");
    Check(live.Length == 3, "three local CLI responses");
}
