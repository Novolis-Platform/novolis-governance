using System.Diagnostics;
using System.Text.Json;

static class NovolisGpr
{
    private const string InventoryCache = "30m";
    private const int CoreFloor = 2000;
    private static int _cachedRemaining = -1;
    private static long _cachedReset;
    private static DateTime _cachedAtUtc = DateTime.MinValue;

    public static void AssertGh()
    {
        if (RunGh("auth", "status") != 0)
            throw new InvalidOperationException("GitHub CLI (gh) is required. Install from https://cli.github.com/");
    }

    public static string AuthToken()
    {
        var (code, stdout, stderr) = CaptureGh("auth", "token");
        if (code != 0 || string.IsNullOrWhiteSpace(stdout))
            throw new InvalidOperationException($"gh auth token failed. Run: gh auth login. {stderr}".Trim());
        return stdout.Trim();
    }

    public static (int Remaining, long ResetUnix) ReadRateLimit()
    {
        if (_cachedRemaining >= 0 && (DateTime.UtcNow - _cachedAtUtc) < TimeSpan.FromSeconds(15))
            return (_cachedRemaining, _cachedReset);

        var (code, stdout, stderr) = CaptureGh("api", "rate_limit", "--jq", "{remaining:.resources.core.remaining,reset:.resources.core.reset}");
        if (code != 0)
            ThrowGhFailure("rate_limit", stderr, stdout);
        using var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(stdout) ? "{}" : stdout);
        var remaining = doc.RootElement.TryGetProperty("remaining", out var rem) ? rem.GetInt32() : 0;
        var reset = doc.RootElement.TryGetProperty("reset", out var rst) ? rst.GetInt64() : 0;
        _cachedRemaining = remaining;
        _cachedReset = reset;
        _cachedAtUtc = DateTime.UtcNow;
        return (remaining, reset);
    }

    public static void EnsureQuota(int minimumRemaining)
    {
        var (remaining, reset) = ReadRateLimit();
        if (remaining >= minimumRemaining)
            return;

        var resetAt = DateTimeOffset.FromUnixTimeSeconds(reset).UtcDateTime;
        throw new InvalidOperationException(
            $"GitHub REST quota remaining is {remaining}, need {minimumRemaining}. Reset at {resetAt:yyyy-MM-dd HH:mm:ss} UTC. Do not retry until then.");
    }

    public static List<JsonElement> ListPackages(string org)
    {
        var all = new List<JsonElement>();
        for (var page = 1; ; page++)
        {
            var endpoint = $"orgs/{org}/packages?package_type=nuget&per_page=100&page={page}";
            var (code, stdout, stderr) = CaptureGh("api", "--cache", InventoryCache, endpoint);
            if (code != 0)
                ThrowGhFailure($"list packages for org {org} (page {page})", stderr, stdout);
            using var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(stdout) ? "[]" : stdout);
            var batch = doc.RootElement.EnumerateArray().Select(e => e.Clone()).ToList();
            if (batch.Count == 0)
                break;
            all.AddRange(batch);
            if (batch.Count < 100)
                break;
        }

        return all;
    }

    public static List<JsonElement> ListVersions(string org, string packageName)
    {
        var all = new List<JsonElement>();
        var encoded = Uri.EscapeDataString(packageName);
        for (var page = 1; ; page++)
        {
            var endpoint = $"orgs/{org}/packages/nuget/{encoded}/versions?per_page=100&page={page}";
            var (code, stdout, stderr) = CaptureGh("api", "--cache", InventoryCache, endpoint);
            if (code != 0)
                ThrowGhFailure($"list versions for {packageName} (page {page})", stderr, stdout);
            using var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(stdout) ? "[]" : stdout);
            var batch = doc.RootElement.EnumerateArray().Select(e => e.Clone()).ToList();
            if (batch.Count == 0)
                break;
            all.AddRange(batch);
            if (batch.Count < 100)
                break;
        }

        return all;
    }

    public static bool IsJunkVersion(string version)
    {
        if (version == "1.0.0")
            return true;
        if (System.Text.RegularExpressions.Regex.IsMatch(version, @"^2026\.1\.(99|100)(\.|$)"))
            return true;
        var three = System.Text.RegularExpressions.Regex.Match(version, @"^2026\.1\.(\d+)$");
        if (three.Success && int.Parse(three.Groups[1].Value) >= 90)
            return true;
        // Manual float-poison seeds (9000+) outrank real GITHUB_RUN_NUMBER builds.
        var seed = System.Text.RegularExpressions.Regex.Match(version, @"^2027\.0\.0\.(\d+)$");
        return seed.Success && int.Parse(seed.Groups[1].Value) >= 9000;
    }

    public static (int Exit, string Stdout, string Stderr) CaptureGh(params string[] arguments)
    {
        GuardSpend(arguments);
        var psi = new ProcessStartInfo("gh")
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        };
        foreach (var arg in arguments)
            psi.ArgumentList.Add(arg);
        using var p = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start gh");
        var stdout = p.StandardOutput.ReadToEnd();
        var stderr = p.StandardError.ReadToEnd();
        p.WaitForExit();
        if (!IsQuotaFree(arguments) && _cachedRemaining > 0)
            _cachedRemaining--;
        return (p.ExitCode, stdout, stderr);
    }

    public static int RunGh(params string[] arguments)
    {
        GuardSpend(arguments);
        var psi = new ProcessStartInfo("gh")
        {
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true,
        };
        foreach (var arg in arguments)
            psi.ArgumentList.Add(arg);
        using var p = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start gh");
        p.StandardOutput.ReadToEnd();
        p.StandardError.ReadToEnd();
        p.WaitForExit();
        if (!IsQuotaFree(arguments) && _cachedRemaining > 0)
            _cachedRemaining--;
        return p.ExitCode;
    }

    private static void GuardSpend(string[] arguments)
    {
        if (IsQuotaFree(arguments))
            return;
        EnsureQuota(CoreFloor);
    }

    private static bool IsQuotaFree(string[] arguments)
    {
        if (arguments.Length == 0)
            return false;
        if (string.Equals(arguments[0], "auth", StringComparison.OrdinalIgnoreCase))
            return true;
        return string.Equals(arguments[0], "api", StringComparison.OrdinalIgnoreCase)
            && arguments.Any(a => string.Equals(a, "rate_limit", StringComparison.OrdinalIgnoreCase));
    }

    private static void ThrowGhFailure(string action, string stderr, string stdout)
    {
        var detail = string.IsNullOrWhiteSpace(stderr) ? stdout : stderr;
        detail = detail.Trim();
        if (detail.Contains("rate limit", StringComparison.OrdinalIgnoreCase)
            || detail.Contains("HTTP 403", StringComparison.OrdinalIgnoreCase)
            || detail.Contains("HTTP 429", StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidOperationException(
                $"GitHub API rate limit while trying to {action}. Stop GPR scans and wait for the reset. {detail}");
        }

        throw new InvalidOperationException($"Failed to {action}: {detail}");
    }
}
