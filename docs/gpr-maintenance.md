# GitHub Packages (GPR) maintenance

Operational runbook for keeping the Novolis org NuGet feed healthy. Floats (`2027.0.*`) only work when the feed has no throwaway versions and packages are linked to their publishing repos.

## Quick overview

```powershell
# Local-only default (floats, local feeds, stale ids, ProjectReference leaks, project-ref mode)
pwsh -File d:\novolis\novolis-governance\scripts\gpr-health-check.ps1 -SkipRemote

# Full health check (one GPR inventory pass + local checkout). Needs >= 3500 REST remaining.
pwsh -File d:\novolis\novolis-governance\scripts\gpr-health-check.ps1 -Remote

# Also verify latest nuspecs do not require missing Novolis dependency versions (slow)
pwsh -File d:\novolis\novolis-governance\scripts\gpr-health-check.ps1 -CheckBrokenDeps

# Inventory table (latest version, repo link, junk flags). Needs >= 3500 REST remaining.
dotnet run --file d:\novolis\novolis-governance\scripts\gpr-package-overview.cs
```

Requires `gh` authenticated with `read:packages` (delete needs `delete:packages` / org admin). Inventory reads use `gh api --cache 30m`. Scripts refuse to start a full scan below 3500 REST remaining and refuse any GitHub call below 2000 remaining. Do not run overview and junk finder back to back without that cache: each full scan lists every package version.

## Scripts

| Script | Purpose | Exit |
|--------|---------|------|
| [`gpr-health-check.ps1`](../scripts/gpr-health-check.ps1) | Local policy by default. `-Remote` adds one GPR inventory pass when REST remaining is at least 3500 | 1 if any hard check fails |
| [`gpr-remote-health.cs`](../scripts/gpr-remote-health.cs) | One package list and one versions list per package; overview counts plus junk hard fail | 1 if unlinked, junk-latest, or junk versions |
| [`gpr-package-overview.ps1`](../scripts/gpr-package-overview.ps1) | Package inventory (latest, versions, linked repo, visibility) | 1 if unlinked or junk present |
| [`gpr-find-junk-versions.ps1`](../scripts/gpr-find-junk-versions.ps1) | List throwaway versions that poison `2027.0.*` | 1 if any found |
| [`gpr-remove-junk-versions.ps1`](../scripts/gpr-remove-junk-versions.ps1) | Delete junk versions (`-WhatIf` first) | 1 on API failure |
| [`gpr-find-broken-deps.ps1`](../scripts/gpr-find-broken-deps.ps1) | Latest nuspec depends on a Novolis version missing from GPR | 1 if broken edges found |
| [`gpr-delete-package-version.ps1`](../scripts/gpr-delete-package-version.ps1) | Delete one package version by id+version (`-WhatIf` first) | 1 on API failure |
| [`find-build-line-floats.ps1`](../scripts/find-build-line-floats.ps1) | Scan `Directory.Packages.props` for `2026.1.N.*` floats | 1 if found |
| [`find-local-nuget-feeds.ps1`](../scripts/find-local-nuget-feeds.ps1) | Scan `nuget.config` for `novolis-local` / folder feeds | 1 if found |
| [`find-stale-package-ids.ps1`](../scripts/find-stale-package-ids.ps1) | Scan for renamed ids (`Host.NAudio`, `Live.Repl`, …) | 1 if found |
| [`verify-nuget-only.cs`](../scripts/verify-nuget-only.cs) | Cross-repo `ProjectReference` / sibling-src hacks in committed `.csproj` | 1 if found |
| [`verify-layer-boundaries.cs`](../scripts/verify-layer-boundaries.cs) | Avalonia isolation + Math→…→Avalonia upward `PackageReference` scan | 1 if found |
| `novolis-solution verify` | Package→project map + LibraryReference copy-drift | 1 if map/copy is wrong |
| [`set-org-nuget-packages-public.ps1`](../scripts/set-org-nuget-packages-public.ps1) | List package visibility (public via UI only) | 1 if any private |
| [`configure-gpr-user-nuget.ps1`](../scripts/configure-gpr-user-nuget.ps1) | Local restore credentials | 0 |

Shared helpers: [`scripts/lib/Gpr.ps1`](../scripts/lib/Gpr.ps1).

## What counts as junk

Real CI versions are **four** segments: `YEAR.MAJOR.MINOR.BUILD` (e.g. `2026.1.6.53`).

Junk (delete on sight):

- `1.0.0`
- `2026.1.99`, `2026.1.100`
- Three-segment `2026.1.N` with `N >= 90` (local/bootstrap stubs)
- Four-segment `2027.0.0.N` with `N >= 9000` (manual float-poison seeds that outrank real `GITHUB_RUN_NUMBER` builds)

Under a platform float `2027.0.*`, `2026.1.99` sorts **above** `2026.1.10.36` and silently wins restore. The same happens with `2027.0.0.9100` over `2027.0.0.78`.

## Cleanup procedure

1. Inventory:

   ```powershell
   pwsh -File novolis-governance/scripts/gpr-find-junk-versions.ps1
   ```

2. Dry-run delete:

   ```powershell
   pwsh -File novolis-governance/scripts/gpr-remove-junk-versions.ps1 -WhatIf
   ```

3. Delete:

   ```powershell
   pwsh -File novolis-governance/scripts/gpr-remove-junk-versions.ps1
   ```

4. If a package **only** had junk versions, the package disappears from the feed. Republish from the owning repo:

   ```powershell
   gh workflow run Merge --repo Novolis-Platform/<repo>
   ```

5. If consumers baked the junk version into a nuspec dependency (exact `version="2026.1.99"`), republish that consumer package too after the real dependency exists.

6. Re-check:

   ```powershell
   pwsh -File d:\novolis\novolis-governance\scripts\gpr-health-check.ps1 -Remote
   ```

## Floating versions

| Pattern | OK? | Notes |
|---------|-----|-------|
| `2027.0.*` | Yes | Platform line — **only** allowed float |
| `2026.1.10.*` / `2027.0.0.*` | No | Build-line float; fails when that build was never published |
| Exact `2026.1.10.32` | Avoid | Prefer `2027.0.*`; pins hide publish races and rot |

Normalize checkout floats by setting `Novolis.*` versions to `2027.0.*` and re-running `find-build-line-floats.cs`. The one-shot rewrite script was retired.

## Broken dependency versions (float poison)

A published package whose nuspec requires a **missing** Novolis dependency version
(e.g. `Live.Protocol 2026.1.10.36` → `LocalIpc 2026.1.10.36` never published) wins
`2027.0.*` restores and fails consumers.

```powershell
# Targeted
pwsh -File novolis-governance/scripts/gpr-find-broken-deps.ps1 -Package Novolis.Audio.Live.Protocol

# Org-wide (slow)
pwsh -File novolis-governance/scripts/gpr-find-broken-deps.ps1

# Delete the poison version, then republish
pwsh -File novolis-governance/scripts/gpr-delete-package-version.ps1 `
  -Package Novolis.Audio.Live.Protocol -Version 2026.1.10.36 -WhatIf
pwsh -File novolis-governance/scripts/gpr-delete-package-version.ps1 `
  -Package Novolis.Audio.Live.Protocol -Version 2026.1.10.36
gh workflow run Merge --repo Novolis-Platform/novolis-audio
```

Policy: [nuget-only-policy.md](nuget-only-policy.md). Publishing: [nuget-setup.md](nuget-setup.md).

## Org workflow permissions

Merge publish needs org default workflow permissions **`write`** (or explicit `packages: write` on the job). Check:

```powershell
gh api orgs/Novolis-Platform/actions/permissions/workflow
```
