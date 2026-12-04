// Find Novolis PackageVersion floats that are not on the platform line.
//
//   dotnet run --file d:\novolis\novolis-governance\scripts\find-build-line-floats.cs

#:property TargetFramework=net11.0
#:property PublishAot=false
#:property PackAsTool=false
#:property ImplicitUsings=enable
#:property Nullable=enable
#:property ManagePackageVersionsCentrally=false
#:include lib/workspace.cs

using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

var root = NovolisWorkspace.Arg(args, "--root", "-Root") ?? NovolisWorkspace.Root();
var buildLineFloat = new Regex(@"^\d+\.\d+\.\d+\.\*(?:-|$)", RegexOptions.CultureInvariant);
var hits = new List<(string File, int Line, string Package, string Version)>();

foreach (var repo in NovolisWorkspace.NovolisRepos(root))
{
    var props = Path.Combine(repo, "Directory.Packages.props");
    if (!File.Exists(props))
        continue;
    var rel = NovolisWorkspace.Rel(root, props);
    var xml = XDocument.Load(props, LoadOptions.SetLineInfo);
    foreach (var item in xml.Descendants().Where(e => e.Name.LocalName == "PackageVersion"))
    {
        var id = (string?)item.Attribute("Include") ?? (string?)item.Attribute("Update") ?? "";
        if (!id.StartsWith("Novolis.", StringComparison.OrdinalIgnoreCase))
            continue;
        var version = ((string?)item.Attribute("Version") ?? item.Element(item.Name.Namespace + "Version")?.Value ?? "").Trim();
        if (buildLineFloat.IsMatch(version))
            hits.Add((rel, ((IXmlLineInfo)item).LineNumber, id, version));
    }
}

if (hits.Count == 0)
{
    Console.WriteLine($"find-build-line-floats: OK (scanned {root})");
    return 0;
}

Console.Error.WriteLine($"Found {hits.Count} build-line float(s). Prefer 2027.0.* or an exact published pin:");
foreach (var hit in hits)
    Console.Error.WriteLine($"  {hit.File}:{hit.Line} {hit.Package} {hit.Version}");
Console.Error.WriteLine("See novolis-governance/docs/nuget-only-policy.md");
return 1;
