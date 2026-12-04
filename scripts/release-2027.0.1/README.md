# 2027.0.1 controlled rollout

The version intent is `2027.0.1`, and CI supplies the fourth segment. Consumer
references stay on `2027.0.*`. A `2027.0.1` CI build sorts above any
`2027.0.0` build without deleting existing versions.

Start with [the evaluated map](generated/waves.md). The JSON manifest contains
the package IDs, TFMs, publishing method, and per-project dependency evidence.
If the manifest has blockers, Wave 01 is the only wave eligible to execute,
and only after a separate preflight re-evaluates it without the other
publishers. A package in the project map but outside the CI
pack solution is not evidence that CI will publish it. Fix the publishing
scope or explicitly reconcile the map before regenerating. A repository-level
cycle must be resolved even when its packages form an acyclic graph: CI builds
and packs the repository as a unit. Do not push cycle members concurrently to
try to brute-force an order.

## Validate and generate

Run these commands from the platform workspace to inspect the plan. Commands
shown use the live `d:\novolis` workspace; all entry points also accept
`-WorkspaceRoot` for a different checkout.

```powershell
pwsh -File d:\novolis\novolis-governance\scripts\release-2027.0.1\Test-RolloutTooling.ps1
pwsh -File d:\novolis\novolis-governance\scripts\release-2027.0.1\New-PublishWaves.ps1 -Check
pwsh -File d:\novolis\novolis-governance\scripts\gpr-health-check.ps1 -SkipRemote
```

`New-PublishWaves.ps1` without switches computes and displays the map without
changing the checkout. Use `-Execute` to regenerate the checked-in artifacts.
Generation and `-Check` return nonzero when the graph is blocked, even if the
diagnostic artifacts were produced or match. Report output is deterministic;
build timestamps and absolute checkout paths are not part of the manifest.

## Execute after the graph is clear

1. Run `Test-ReleasePrerequisites.ps1 -Execute`. This checks the published
   shared workflow, package-mode protection, checkout state, and graph drift.
2. Run the generated `Prepare-Wave-NN.ps1 -Execute`, then inspect its version
   and workflow diffs. The caller workflow change is staged with the bump so a
   library still requires only one main push. `Push-Wave-NN.ps1 -Execute` makes
   that push; for a release-only publisher, it creates exactly one published
   `v2027.0.1` GitHub Release at the pushed commit.
3. Wait separately for CI to finish, then run `Verify-Wave-NN.ps1 -Execute`
   once. It verifies the wave from fresh NuGet restores with no sibling
   fallback. It checks all manifest TFMs and that packages landed on the new
   line for the expected commit. Tools are installed into a temporary directory
   to check their package type and version; none are run.
4. Repeat for the next wave only after the previous verification succeeded.
   When all waves pass, run `Test-PublishedClosure.ps1 -Execute` to recheck the
   full set. Run `Invoke-ConsumerVersion.ps1 -Action Prepare -Execute`, then
   `-Action Push -Execute` to align the non-package repositories. Finish with
   `Test-ReleaseVersionLine.ps1 -Execute` and `Test-ConsumerRestore.ps1 -Execute`.
   The latter restores and builds the app catalog from the pushed commits in
   an isolated workspace; it does not dispatch an app release or create installers.

To push only Wave 01 while the full graph is blocked, run
`Test-ReleasePrerequisites.ps1 -IndependentWaveOne -Execute`, followed by the
normal Wave 01 scripts. The preflight requires the scoped graph to match the
manifest and resolve every Novolis package edge without another repository.
It preserves dirty lock files by using a clean local clone when needed. The
receipt authorizes only Wave 01; it does not unlock Wave 02 or final closure.

Every action defaults to dry run. The executing scripts record local receipts
under the governance checkout’s Git directory, scoped to the manifest hash.
Rerun the same prepare or push script to resume an interrupted wave. The scripts
reject unrelated changes and do not force-push. Do not regenerate to a different
manifest midway through an active rollout without reviewing completed receipts.

The NuGet gates require a .NET 11 SDK and the platform workloads for the
requested TFMs. Authenticate to the `github` source using your NuGet credential
provider or the `NuGetPackageSourceCredentials_github` process environment
variable. The script does not copy credentials into its temporary config.
There are no workflow status loops, full-org scans, direct package pushes, or
package deletions. The normal scheduled landing refresh can pick up the releases
together without an extra org-wide job per version bump.
