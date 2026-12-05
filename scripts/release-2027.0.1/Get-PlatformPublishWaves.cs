#!/usr/bin/env dotnet
#:property TargetFramework=net11.0
#:property PublishAot=false
#:property UseAppHost=false
#:property PackAsTool=false
#:property ImplicitUsings=enable
#:property Nullable=enable
#:property ManagePackageVersionsCentrally=false

using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml.Linq;

const string line = "2027.0.1";
const string sharedMerge = "uses: Novolis-Platform/novolis-workflows/.github/workflows/dotnet-merge-publish.yml@main";
var comparer = StringComparer.OrdinalIgnoreCase;
var json = new JsonSerializerOptions { WriteIndented = true, PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

try
{
    if (args is ["--self-test"])
    {
        SelfTest();
        return 0;
    }

    if (args is not [var root, var scripts, var output, .. var scope]
        || (scope.Length != 0 && scope is not ["--only", _, ..]))
        throw new ArgumentException("Expected WORKSPACE_ROOT SCRIPT_DIRECTORY OUTPUT_DIRECTORY [--only PUBLISHER ...] or --self-test.");
    var selected = scope.Skip(1).ToHashSet(comparer);
    var map = XDocument.Load(Path.Combine(root, "novolis-governance/build/generated/Novolis.PackageToProject.props"))
        .Descendants("NovolisPackageProject")
        .ToDictionary(e => (string)e.Attribute("Include")!,
            e => e.Element("ProjectPath")!.Value.Replace("$(NovolisLibraryRoot)\\", "").Replace('\\', '/'), comparer);
    var projectsByPath = map.ToLookup(kv => kv.Value, kv => kv.Key, comparer);
    var repoNames = Directory.EnumerateDirectories(root).Select(p => Path.GetFileName(p)!)
        .Where(r => (selected.Count == 0 || selected.Contains(r)) && File.Exists(Path.Combine(root, r, "build/version.json")))
        .Order(StringComparer.Ordinal).ToArray();
    var repositories = new List<Repository>();
    var errors = new SortedSet<string>(StringComparer.Ordinal);
    var scopes = new Dictionary<string, (HashSet<string> Pack, HashSet<string> Build)>(comparer);

    foreach (var name in repoNames)
    {
        var repo = Path.Combine(root, name);
        var merge = ReadOptional(Path.Combine(repo, ".github/workflows/merge.yml"));
        var release = ReadOptional(Path.Combine(repo, ".github/workflows/release.yml"));
        var kind = name switch
        {
            "novolis-tools" or "novolis-analyzers" => "release",
            "novolis-apps" or "novolis-utilities" or "novolis-lab" or "novolis-mobile-experience" or "novolis-governance" => "consumer",
            "novolis-reach" or "novolis-wirefish" => "excluded",
            _ when merge.Contains(sharedMerge, StringComparison.Ordinal) => "merge",
            _ => "excluded"
        };
        var reason = name switch
        {
            "merglyph" => "Separate product repository; product releases are not part of platform package publication.",
            "novolis-install" => "Deployment/install repository; no Novolis package publishing workflow.",
            "novolis-template-dotnet" => "Repository skeleton with no pack solution; does not publish.",
            "novolis-reach" => "Retired library publisher; the product now ships from novolis-apps.",
            "novolis-wirefish" => "Redirect repository; the package now ships from novolis-messaging.",
            _ => ""
        };
        if (kind == "excluded" && reason == "")
            errors.Add($"Unclassified repository: {name}");
        if (kind == "release" && (!release.Contains("dotnet-release-publish.yml@main", StringComparison.Ordinal)
            || !Regex.IsMatch(release, @"(?m)^    types: \[published\]\r?$")))
            errors.Add($"{name}: missing expected published-release trigger.");
        if (kind == "merge" && (!Regex.IsMatch(merge, @"(?m)^    branches: \[main\]\r?$")
            || !Regex.IsMatch(merge, @"(?m)^      skip_publish: \$\{\{ inputs\.skip_publish == true \}\}\r?$")))
            errors.Add($"{name}: unsupported Merge workflow; verify push and publish configuration.");

        var tracked = Run("git", repo, "ls-files", "-z", "--", "*.csproj", "*.slnx", "*.sln", "build/version.json", "**/build/version.json")
            .Split('\0', StringSplitOptions.RemoveEmptyEntries).Order(StringComparer.Ordinal).ToArray();
        foreach (var nested in tracked.Where(p => p.EndsWith("/build/version.json", StringComparison.Ordinal) && p != "build/version.json"))
        {
            if (name == "novolis-templates" && nested == "src/Novolis.Templates/content/Novolis.Templates.GitHubSolution/build/version.json")
                repositories.Add(new($"{name}/{nested}", "excluded", "Version of generated template content, not a platform checkout.", null, []));
            else
                errors.Add($"Unclassified nested version file: {name}/{nested}");
        }

        string? solution = null;
        if (kind is "merge" or "release")
        {
            var rootSolutions = tracked.Where(p => !p.Contains('/') && p.EndsWith(".slnx", StringComparison.Ordinal)).ToArray();
            if (rootSolutions.Length == 0)
                rootSolutions = tracked.Where(p => !p.Contains('/') && p.EndsWith(".sln", StringComparison.Ordinal)).ToArray();
            if (rootSolutions.Length == 0)
                throw new InvalidOperationException($"{name}: no root CI solution.");
            solution = rootSolutions[0];
            var pack = SolutionProjects(repo, solution).ToHashSet(comparer);
            var build = pack.ToHashSet(comparer);
            if (kind == "merge")
                build.UnionWith(tracked.Where(p => p.StartsWith("tests/", StringComparison.Ordinal) && p.EndsWith(".csproj", StringComparison.Ordinal)
                    && Regex.IsMatch(File.ReadAllText(Path.Combine(repo, p)), @"TUnit|Microsoft\.NET\.Test\.Sdk|xunit|NUnit")));
            scopes.Add(name, (pack, build));
        }
        repositories.Add(new(name, kind, reason, solution, []));
    }

    var evaluations = Evaluate(root, scripts, scopes);
    var packages = new Dictionary<string, PublishedPackage>(comparer);
    foreach (var group in evaluations.Where(e => e.Kind == "Project" && e.Packable
            && scopes[Owner(e.Project)].Pack.Contains(WithinRepo(e.Project))).GroupBy(e => e.Value, comparer))
    {
        var paths = group.Select(e => e.Project).Distinct(comparer).ToArray();
        var knownSmokePackage = group.Key == "Novolis.TemplateSmokeTest" && paths is
            ["novolis-smoketest/src/Novolis.TemplateSmokeTest/Novolis.TemplateSmokeTest.csproj"];
        if (paths.Length != 1 || (!knownSmokePackage && (!map.TryGetValue(group.Key, out var mapped) || !comparer.Equals(mapped, paths[0]))))
        {
            errors.Add($"Pack output and package map disagree for {group.Key}: {string.Join(", ", paths)} (map: {mappedPath(group.Key)}).");
            continue;
        }
        packages.Add(group.Key, new(group.Key, paths[0], group.Any(e => e.Tool),
            group.Select(e => e.Framework).Distinct(StringComparer.Ordinal).Order(StringComparer.Ordinal).ToArray()));
    }
    foreach (var (id, path) in map)
        if (scopes.ContainsKey(Owner(path)) && !packages.ContainsKey(id))
            errors.Add($"Mapped package {id} ({path}) is not packable in its CI solution under the evaluated configuration.");

    var edges = new List<Edge>();
    var centralVersions = evaluations.Where(e => e.Kind == "CentralVersion")
        .ToLookup(e => (e.Project, e.Framework, e.Value.ToUpperInvariant()));
    foreach (var item in evaluations.Where(e => e.Kind is "Package" or "Library" or "Reference"))
    {
        var from = Owner(item.Project);
        if (item.Kind == "Reference")
        {
            if (!comparer.Equals(from, Owner(item.Value)))
                errors.Add($"{item.Project}: direct cross-repository ProjectReference to {item.Value}.");
            continue; // Same-repo projects are evaluated recursively and ship in the same wave.
        }
        if (!item.Value.StartsWith("Novolis.", StringComparison.OrdinalIgnoreCase))
            continue;
        var requirements = item.Version.Length != 0 ? [item.Version]
            : centralVersions[(item.Project, item.Framework, item.Value.ToUpperInvariant())].Select(e => e.Version).Distinct().ToArray();
        foreach (var requirement in requirements)
            if (Regex.IsMatch(requirement, @"(?:^|\[)2027\.0\.0\.\d+(?:\]|$)|^\d+\.\d+\.\d+\.\*(?:-|$)"))
                errors.Add($"{item.Project} [{item.Framework}]: {item.Value} uses old-line pin or build-segment float {requirement}.");
        var (to, error) = ResolveDependency(item.Project, item.Framework, item.Value, packages);
        if (error is not null)
        {
            errors.Add(error);
            continue;
        }
        if (to is not null)
            edges.Add(new(from, to, item.Project, item.Framework, packages[item.Value].Id,
                packages.Values.Any(p => comparer.Equals(p.Project, item.Project)) ? "pack-project" : "ci-only-project"));
    }

    edges = edges.Distinct().OrderBy(e => e.From, StringComparer.Ordinal).ThenBy(e => e.To, StringComparer.Ordinal)
        .ThenBy(e => e.Project, StringComparer.Ordinal).ThenBy(e => e.Framework, StringComparer.Ordinal)
        .ThenBy(e => e.Package, StringComparer.Ordinal).ToList();
    foreach (var edge in edges)
    {
        var blocked = TerminalOrTestingEdge(edge.From, edge.To, edge.Project);
        if (blocked is not null)
            errors.Add($"{edge.Project} → {edge.Package}: {blocked}");
    }
    // Test projects stay in the manifest as ci-only evidence. They do not stretch the publish spine.
    var dependencies = scopes.Keys.ToDictionary(r => r,
        r => edges.Where(e => e.From == r && e.Scope == "pack-project").Select(e => e.To).ToHashSet(comparer), comparer);
    var verifiedPrefix = JsonSerializer.Deserialize<string[][]>(File.ReadAllText(Path.Combine(scripts, "verified-prefix.json")))
        ?? throw new InvalidOperationException("The verified wave prefix is missing.");
    var frozen = selected.Count == 0 ? verifiedPrefix : verifiedPrefix.Where(w => w.Any(selected.Contains)).ToArray();
    var (waves, cycles) = Layer(dependencies, frozen);
    var unscheduled = scopes.Keys.Except(waves.SelectMany(w => w), comparer).Order(StringComparer.Ordinal).ToArray();
    foreach (var cycle in cycles)
        errors.Add($"Repository cycle: {string.Join(", ", cycle)}");
    repositories = repositories.Select(r => r with
    {
        Packages = packages.Values.Where(p => Owner(p.Project) == r.Name).OrderBy(p => p.Id, StringComparer.Ordinal).ToArray()
    }).OrderBy(r => r.Name, StringComparer.Ordinal).ToList();
    foreach (var r in repositories.Where(r => r.Kind is "merge" or "release" && r.Packages.Length == 0))
        errors.Add($"{r.Name}: no published packages.");
    foreach (var missing in selected.Except(scopes.Keys, comparer))
        errors.Add($"{missing}: selected repository is not a package publisher.");

    var manifest = new { line, repositories, waves, edges, unscheduled, blockers = errors.ToArray() };
    Directory.CreateDirectory(output);
    var manifestText = JsonSerializer.Serialize(manifest, json).Replace("\r\n", "\n") + "\n";
    Save("waves.json", manifestText);
    var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(manifestText)));
    for (var i = 0; i < waves.Count; i++)
    {
        foreach (var action in new[] { "Prepare", "Push", "Verify" })
        {
            var number = (i + 1).ToString("00");
            Save($"{action}-Wave-{number}.ps1", $"""
                #Requires -Version 7.0
                # Generated from waves.json; regenerate with New-PublishWaves.ps1.
                [CmdletBinding()]
                param([string]$WorkspaceRoot, [switch]$Execute)
                & (Join-Path $PSScriptRoot '../Invoke-Wave.ps1') -Action {action} -Wave {i + 1} -ManifestHash '{hash}' -WorkspaceRoot $WorkspaceRoot -Execute:$Execute
                """ + "\n");
        }
    }
    Save("waves.md", "# 2027.0.1 publication order\n\n"
        + (errors.Count == 0 ? "" : "The full rollout is blocked. The waves below form the acyclic prefix. A wave can run only after its prefix passes scoped preflight and all preceding waves are verified.\n\n")
        + string.Join("", waves.Select((w, index) => $"- Wave {index + 1:00}: {string.Join(", ", w)}\n"))
        + "\n## Non-publishers\n\n"
        + string.Join("", repositories.Where(r => r.Kind is "consumer" or "excluded")
            .Select(r => $"- `{r.Name}`: {r.Kind}{(r.Reason == "" ? "" : $" — {r.Reason}")}\n"))
        + "\n## Blockers\n\n" + (errors.Count == 0 ? "None.\n" : string.Join("", errors.Select(e => $"- {e}\n")))
        + "\n## Cycle evidence\n\n"
        + string.Join("", cycles.SelectMany(cycle => edges.Where(e => cycle.Contains(e.From) && cycle.Contains(e.To))
            .GroupBy(e => (e.From, e.To, e.Scope)).Select(g => g.First())
            .Select(e => $"- `{e.Project}` → `{e.Package}` ({e.Scope})\n")))
        + (unscheduled.Length == 0 ? "" : $"\nUnscheduled publishers (cycle members or downstream): {string.Join(", ", unscheduled)}.\n")
        + "\nProject and framework evidence for each edge is in `waves.json`.\n");
    Console.WriteLine($"{repositories.Count} version files, {packages.Count} packages, {waves.Count} waves, {errors.Count} blockers.");
    foreach (var error in errors)
        Console.Error.WriteLine(error);
    return errors.Count == 0 ? 0 : 1;

    string mappedPath(string id) => map.GetValueOrDefault(id, "absent");
    void Save(string name, string content) => File.WriteAllText(Path.Combine(output, name), content.Replace("\r\n", "\n"), new UTF8Encoding(false));
}
catch (Exception ex)
{
    Console.Error.WriteLine(ex.Message);
    return 2;
}

static string ReadOptional(string path) => File.Exists(path) ? File.ReadAllText(path) : "";
static string Owner(string project) => project.Split('/')[0];
static string WithinRepo(string project) => project[(project.IndexOf('/') + 1)..];
static string Relative(string root, string path) => Path.GetRelativePath(root, path).Replace('\\', '/');

static string? TerminalOrTestingEdge(string from, string to, string project)
{
    if (to is "novolis-apps" or "novolis-lab" or "novolis-tools" or "novolis-utilities")
        return $"{from} must not depend on terminal {to}.";
    var testProject = project.Contains("/tests/", StringComparison.OrdinalIgnoreCase);
    if (StringComparer.OrdinalIgnoreCase.Equals(to, "novolis-testing")
        && !StringComparer.OrdinalIgnoreCase.Equals(from, "novolis-testing")
        && !testProject)
        return $"{from} must not depend on novolis-testing.";
    if (StringComparer.OrdinalIgnoreCase.Equals(from, "novolis-testing")
        && !StringComparer.OrdinalIgnoreCase.Equals(to, "novolis-testing"))
        return "novolis-testing must not depend on another Novolis repository.";
    return null;
}

static (string? Owner, string? Error) ResolveDependency(string project, string framework, string id, Dictionary<string, PublishedPackage> packages)
{
    if (!packages.TryGetValue(id, out var dependency))
        return (null, $"{project} [{framework}]: no publishing project for {id}.");
    var source = Owner(project);
    var target = Owner(dependency.Project);
    return (StringComparer.OrdinalIgnoreCase.Equals(source, target) ? null : target, null);
}

static IEnumerable<string> SolutionProjects(string repo, string solution)
{
    var path = Path.Combine(repo, solution);
    return solution.EndsWith(".slnx", StringComparison.OrdinalIgnoreCase)
        ? XDocument.Load(path).Descendants("Project").Select(e => ((string)e.Attribute("Path")!).Replace('\\', '/'))
            .Where(p => p.EndsWith(".csproj", StringComparison.OrdinalIgnoreCase))
        : Regex.Matches(File.ReadAllText(path), "(?m)^Project\\([^\\r\\n]*?=\\s*\"[^\"]+\",\\s*\"([^\"]+\\.csproj)\"")
            .Select(m => m.Groups[1].Value.Replace('\\', '/'));
}

static List<Evaluation> Evaluate(string root, string scripts, Dictionary<string, (HashSet<string> Pack, HashSet<string> Build)> scopes)
{
    var temp = Directory.CreateTempSubdirectory("novolis-rollout-eval-").FullName;
    try
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var queue = scopes.SelectMany(s => s.Value.Build.Select(p => $"{s.Key}/{p}")).ToArray();
        var results = new List<Evaluation>();
        while (queue.Length != 0)
        {
            seen.UnionWith(queue);
            var target = Path.Combine(temp, "traversal.proj");
            var projects = queue.Order(StringComparer.Ordinal).Select(p => new XElement("ProjectToInspect",
                new XAttribute("Include", Path.GetFullPath(Path.Combine(root, p)))));
            new XDocument(new XElement("Project",
                new XElement("ItemGroup", projects),
                new XElement("Target", new XAttribute("Name", "Inspect"), new XAttribute("Returns", "@(Inspected)"),
                    new XElement("MSBuild",
                        new XAttribute("Projects", "@(ProjectToInspect)"), new XAttribute("Targets", "_RolloutEvaluate"),
                        new XAttribute("BuildInParallel", "true"),
                        new XElement("Output", new XAttribute("TaskParameter", "TargetOutputs"), new XAttribute("ItemName", "Inspected"))))))
                .Save(target);
            var import = Path.Combine(scripts, "Evaluate.targets");
            var raw = Run("dotnet", root, "msbuild", target, "-nologo", "-v:quiet", "-m:4", "-nr:false",
                "-getTargetResult:Inspect", "-p:Configuration=Release", "-p:CI=true", "-p:GITHUB_ACTIONS=true",
                "-p:EnableWindowsTargeting=true", "-p:NovolisEnableAndroid=true", "-p:NovolisUseProjectReferences=false",
                // Governance's advisory analyzer references are injected only if their sibling source is present.
                // They are not dependencies on analyzer packages and do not belong in the publication graph.
                "-p:NovolisOneTypePerFile=false", "-p:NovolisReadabilityComplexity=false", "-p:NovolisStackAnalyzers=false",
                "-p:NovolisLibraryReferencePreferPackage=true", $"-p:CustomAfterMicrosoftCommonTargets={import}",
                $"-p:CustomAfterMicrosoftCommonCrossTargetingTargets={import}");
            var start = raw.IndexOf('{');
            if (start < 0)
                throw new InvalidOperationException($"MSBuild did not return evaluation JSON: {raw}");
            using var doc = JsonDocument.Parse(raw[start..]);
            var batch = doc.RootElement.GetProperty("TargetResults").GetProperty("Inspect").GetProperty("Items")
                .EnumerateArray().Select(e =>
                {
                    string Get(string p) => e.TryGetProperty(p, out var prop) ? prop.GetString() ?? "" : "";
                    var kind = Get("Kind");
                    var value = Get("Identity");
                    return new Evaluation(Relative(root, Get("SourceProject")), Get("Framework"), kind,
                        kind == "Reference" ? Relative(root, value) : value,
                        Get("Packable").Equals("true", StringComparison.OrdinalIgnoreCase),
                        Get("Tool").Equals("true", StringComparison.OrdinalIgnoreCase),
                        Get("VersionOverride") is { Length: > 0 } version ? version : Get("Version"));
                }).ToArray();
            foreach (var project in queue.Except(batch.Where(e => e.Kind == "Project").Select(e => e.Project), seen.Comparer))
                throw new InvalidOperationException($"Missing MSBuild project evaluation: {project}");
            results.AddRange(batch);
            queue = batch.Where(e => e.Kind == "Reference" && Owner(e.Value) == Owner(e.Project) && !seen.Contains(e.Value))
                .Select(e => e.Value).Distinct(seen.Comparer).ToArray();
        }
        return results;
    }
    finally { Directory.Delete(temp, true); }
}

static (List<string[]> Waves, List<string[]> Cycles) Layer(
    Dictionary<string, HashSet<string>> dependencies, string[][]? prefix = null)
{
    var remaining = dependencies.Keys.ToHashSet(dependencies.Comparer);
    var waves = new List<string[]>();
    foreach (var wave in prefix ?? [])
    {
        var index = waves.Count + 1;
        if (wave.Length == 0 || wave.Distinct(dependencies.Comparer).Count() != wave.Length ||
            wave.Any(r => !remaining.Contains(r) || dependencies[r].Overlaps(remaining)))
            throw new InvalidOperationException($"Verified Wave {index:00} no longer matches an independent dependency layer.");
        waves.Add(wave);
        remaining.ExceptWith(wave);
    }

    while (remaining.Count > 0)
    {
        var ready = remaining.Where(r => !dependencies[r].Overlaps(remaining)).Order(StringComparer.Ordinal).ToArray();
        if (ready.Length == 0)
            break;
        waves.Add(ready);
        remaining.ExceptWith(ready);
    }

    var cycles = new List<string[]>();
    var visited = new HashSet<string>(dependencies.Comparer);
    foreach (var node in remaining.Order(StringComparer.Ordinal))
    {
        if (!visited.Add(node))
            continue;
        var reachable = Reach(node);
        var component = reachable.Where(r => Reach(r).Contains(node)).Order(StringComparer.Ordinal).ToArray();
        visited.UnionWith(component);
        if (component.Length > 1 || dependencies[node].Contains(node))
            cycles.Add(component);
    }
    return (waves, cycles);

    HashSet<string> Reach(string node)
    {
        var found = new HashSet<string>(dependencies.Comparer) { node };
        var work = new Queue<string>([node]);
        while (work.TryDequeue(out var current))
            foreach (var next in dependencies[current].Where(remaining.Contains))
                if (found.Add(next))
                    work.Enqueue(next);
        return found;
    }
}

static void SelfTest()
{
    var cases = new Dictionary<string, HashSet<string>> { ["c"] = ["b"], ["b"] = ["a"], ["a"] = [], ["d"] = [] };
    var (waves, cycles) = Layer(cases);
    if (cycles.Count != 0 || string.Join("/", waves.Select(w => string.Join(",", w))) != "a,d/b/c")
        throw new InvalidOperationException("Layering regression.");
    (waves, cycles) = Layer(cases, [["a"], ["b"]]);
    if (cycles.Count != 0 || string.Join("/", waves.Select(w => string.Join(",", w))) != "a/b/c,d")
        throw new InvalidOperationException("Verified waves were merged with newly eligible publishers.");
    try
    {
        Layer(cases, [["b"]]);
        throw new Exception("Verified prefix accepted an unpublished dependency.");
    }
    catch (InvalidOperationException ex) when (ex.Message.StartsWith("Verified Wave 01", StringComparison.Ordinal)) { }
    cases["a"].Add("b");
    (waves, cycles) = Layer(cases);
    if (waves.Count != 1 || cycles.Count != 1 || !cycles[0].SequenceEqual(new[] { "a", "b" }))
        throw new InvalidOperationException("Cycle detection regression.");
    var packages = new Dictionary<string, PublishedPackage>(StringComparer.OrdinalIgnoreCase)
    {
        ["Novolis.One"] = new("Novolis.One", "a/src/One.csproj", false, ["net11.0"]),
        ["Novolis.Two"] = new("Novolis.Two", "a/src/Two.csproj", false, ["net11.0"])
    };
    if (ResolveDependency("a/src/Two.csproj", "net11.0", "novolis.One", packages) != (null, null)
        || ResolveDependency("b/tests/Test.csproj", "net11.0", "Novolis.Two", packages) != ("a", null)
        || ResolveDependency("b/tests/Test.csproj", "net11.0", "Novolis.Unpublished", packages).Error is null)
        throw new InvalidOperationException("Repository collapse or unmatched package regression.");
    if (TerminalOrTestingEdge("novolis-avalonia", "novolis-tools", "novolis-avalonia/src/A.csproj") is null
        || TerminalOrTestingEdge("novolis-io", "novolis-testing", "novolis-io/src/Novolis.IO.Ndjson/Novolis.IO.Ndjson.csproj") is null
        || TerminalOrTestingEdge("novolis-io", "novolis-testing", "novolis-io/tests/Novolis.IO.Budget/Novolis.IO.Budget.csproj") is not null
        || TerminalOrTestingEdge("novolis-testing", "novolis-math", "novolis-testing/src/Novolis.Testing.TUnit/Novolis.Testing.TUnit.csproj") is null
        || TerminalOrTestingEdge("novolis-audio", "novolis-manuscript", "novolis-audio/src/A.csproj") is not null)
        throw new InvalidOperationException("Terminal or testing edge regression.");
    Console.WriteLine("Graph self-tests passed.");
}

static string Run(string exe, string directory, params string[] arguments)
{
    var info = new ProcessStartInfo(exe) { WorkingDirectory = directory, UseShellExecute = false, CreateNoWindow = true,
        RedirectStandardOutput = true, RedirectStandardError = true };
    foreach (var arg in arguments)
        info.ArgumentList.Add(arg);
    using var process = Process.Start(info) ?? throw new InvalidOperationException($"Cannot start {exe}.");
    var stdout = process.StandardOutput.ReadToEndAsync();
    var stderr = process.StandardError.ReadToEndAsync();
    process.WaitForExit();
    var output = stdout.GetAwaiter().GetResult();
    if (process.ExitCode != 0)
        throw new InvalidOperationException($"{exe} exited {process.ExitCode} in {directory}\n{stderr.GetAwaiter().GetResult()}\n{output}");
    return output;
}

record Evaluation(string Project, string Framework, string Kind, string Value, bool Packable, bool Tool, string Version);
record PublishedPackage(string Id, string Project, bool Tool, string[] Frameworks);
record Repository(string Name, string Kind, string Reason, string? Solution, PublishedPackage[] Packages);
record Edge(string From, string To, string Project, string Framework, string Package, string Scope);
