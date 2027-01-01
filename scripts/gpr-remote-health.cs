// One GitHub Packages inventory pass: overview counts plus junk-version hard fail.
//
//   dotnet run --file d:\novolis\novolis-governance\scripts\gpr-remote-health.cs

#:property TargetFramework=net11.0
#:property PublishAot=false
#:property PackAsTool=false
#:property ImplicitUsings=enable
#:property Nullable=enable
#:property ManagePackageVersionsCentrally=false
#:include lib/gpr.cs

using System.Text.Json;

var org = "Novolis-Platform";
for (var i = 0; i < args.Length; i++)
{
    if ((string.Equals(args[i], "--org", StringComparison.OrdinalIgnoreCase)
         || string.Equals(args[i], "-Org", StringComparison.OrdinalIgnoreCase))
        && i + 1 < args.Length)
        org = args[i + 1];
}

NovolisGpr.AssertGh();
// One package list (~6 pages) plus one versions page per package. Leave headroom.
NovolisGpr.EnsureQuota(3500);

var packages = NovolisGpr.ListPackages(org);
var unlinked = 0;
var junkLatest = 0;
var withJunk = 0;
var hits = new List<(string Package, string Version, string Repository)>();

foreach (var pkg in packages)
{
    var name = pkg.GetProperty("name").GetString() ?? "";
    var repo = pkg.TryGetProperty("repository", out var repository) && repository.TryGetProperty("full_name", out var full)
        ? full.GetString()
        : null;
    if (string.IsNullOrWhiteSpace(repo))
        unlinked++;

    var versions = NovolisGpr.ListVersions(org, name);
    var latest = versions.Count > 0 ? versions[0].GetProperty("name").GetString() : null;
    if (latest is not null && NovolisGpr.IsJunkVersion(latest))
        junkLatest++;

    var packageJunk = 0;
    foreach (var versionElement in versions)
    {
        var version = versionElement.GetProperty("name").GetString() ?? "";
        if (!NovolisGpr.IsJunkVersion(version))
            continue;
        packageJunk++;
        hits.Add((name, version, repo ?? "(none)"));
    }

    if (packageJunk > 0)
        withJunk++;
}

Console.WriteLine($"Org: {org}  packages: {packages.Count}  unlinked: {unlinked}  junk-latest: {junkLatest}  with-junk: {withJunk}");

if (hits.Count == 0)
{
    Console.WriteLine($"gpr-remote-health: OK (no junk versions in {org})");
    return unlinked > 0 || junkLatest > 0 ? 1 : 0;
}

Console.Error.WriteLine($"Found {hits.Count} junk version(s) that can poison 2027.0.* floats:");
foreach (var hit in hits.OrderBy(h => h.Package).ThenBy(h => h.Version))
    Console.Error.WriteLine($"  {hit.Package} {hit.Version} {hit.Repository}");
Console.Error.WriteLine("Remove with gpr-remove-junk-versions.ps1 (stays PowerShell).");
return 1;
