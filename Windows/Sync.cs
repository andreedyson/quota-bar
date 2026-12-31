using System.Diagnostics;
using System.Text.Json.Nodes;

static class Sync
{
    // Resolve absolute executables only. For npm use the package entry point directly,
    // avoiding cmd.exe quoting and keeping JSON arguments intact.
    static ProcessStartInfo Command(Source source)
    {
        var (name, entry, args) = source switch
        {
            Source.Codex => ("codex", @"@openai\codex\bin\codex.js", new[] { "app-server" }),
            Source.Claude => ("claude", @"@anthropic-ai\claude-code\cli.js",
                new[] { "-p", "/usage", "--output-format", "json", "--no-session-persistence",
                    "--strict-mcp-config", "--settings", """{"disableAllHooks":true}""" }),
            Source.Antigravity => ("agy", "", new[] { "usage", "--json" }),
            _ => throw new ArgumentException()
        };
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var dirs = (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator)
            .Select(p => p.Trim('"')).Where(Path.IsPathFullyQualified)
            .Concat([Path.Combine(home, ".local", "bin"), Path.Combine(home, ".gemini", "bin"),
                Path.Combine(home, ".codex", "packages", "standalone", "current", "bin"),
                Path.Combine(home, ".antigravity", "antigravity", "bin"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "npm"),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "nodejs")]).Where(Path.IsPathFullyQualified).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
        string? Find(string path) => dirs.Select(d => Path.Combine(d, path)).FirstOrDefault(File.Exists);
        var info = new ProcessStartInfo {
            WorkingDirectory = home, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true
        };
        if (Find(name + ".exe") is { } exe) info.FileName = exe;
        else if (entry != "" && Find(Path.Combine("node_modules", entry)) is { } script && Find("node.exe") is { } node)
        {
            info.FileName = node;
            info.ArgumentList.Add(script);
        }
        else throw new FileNotFoundException();
        foreach (var arg in args) info.ArgumentList.Add(arg);
        return info;
    }

    public static async Task<Limit[]> Read(Source source, CancellationToken stop)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stop);
        timeout.CancelAfter(TimeSpan.FromSeconds(30));
        var token = timeout.Token;
        using var proc = Process.Start(Command(source))!;
        try
        {
            proc.BeginErrorReadLine();
            if (source == Source.Codex)
            {
                await proc.StandardInput.WriteLineAsync("""{"id":1,"method":"initialize","params":{"clientInfo":{"name":"quotabar","title":"QuotaBar","version":"1.0"}}}""");
                await proc.StandardInput.WriteLineAsync("""{"method":"initialized"}""");
                await proc.StandardInput.WriteLineAsync("""{"id":2,"method":"account/rateLimits/read"}""");
                while (await proc.StandardOutput.ReadLineAsync(token) is { } line)
                    if (JsonNode.Parse(line)?["id"]?.ToString() == "2")
                        return Usage.Parse(source, line, DateTimeOffset.Now);
                throw new FormatException();
            }
            proc.StandardInput.Close();
            string json = await proc.StandardOutput.ReadToEndAsync(token);
            await proc.WaitForExitAsync(token);
            if (proc.ExitCode != 0) throw new InvalidOperationException();
            return Usage.Parse(source, json, DateTimeOffset.Now);
        }
        finally
        {
            try { if (!proc.HasExited) proc.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { }
        }
    }
}

// Keep explicit removals across restarts, including when the last row is removed.
sealed record SavedUsage(List<Provider> Items, HashSet<Source> Removed)
{
    public static SavedUsage Load(string json)
    {
        if (json.TrimStart().StartsWith('['))
            return new(System.Text.Json.JsonSerializer.Deserialize<List<Provider>>(json)!, []);
        var state = System.Text.Json.JsonSerializer.Deserialize<SavedUsage>(json);
        return state is { Items: not null, Removed: not null } ? state : throw new System.Text.Json.JsonException();
    }

    public bool Missing(Source source) => !Removed.Contains(source) && !Items.Any(p => p.Source == source);

    public async Task<Provider[]> Discover(Func<Source, CancellationToken, Task<Limit[]>> read, CancellationToken stop)
    {
        Source[] sources = [Source.Codex, Source.Claude, Source.Antigravity];
        var readings = await Task.WhenAll(sources.Where(Missing).Select(async source => {
            try
            {
                var limits = await read(source, stop);
                if (limits.Length == 0) return null;
                return new Provider(source == Source.Claude ? "Claude Code" : source.ToString(),
                    source, limits, DateTimeOffset.Now, true);
            }
            catch (Exception) when (!stop.IsCancellationRequested)
            {
                // Uninstalled, signed out or unavailable. Retry without inventing quota.
                return null;
            }
        }));
        return readings.OfType<Provider>().ToArray();
    }
}
