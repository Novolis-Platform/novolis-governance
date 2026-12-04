# 2027.0.1 publication order

The full rollout is blocked. The waves below are the acyclic prefix only. Wave 01 requires its independent preflight; all later waves are blocked.

- Wave 01: novolis-analyzers, novolis-aspire, novolis-astro, novolis-codegen, novolis-commands, novolis-economy, novolis-http, novolis-inference, novolis-inspection, novolis-language, novolis-mapping, novolis-math, novolis-msbuild, novolis-scheduling, novolis-scripting, novolis-smoketest, novolis-templates, novolis-video
- Wave 02: novolis-civics, novolis-machinelearning, novolis-modeling, novolis-pdf, novolis-physics, novolis-raylib, novolis-silk, novolis-time, novolis-xsd
- Wave 03: novolis-documents, novolis-geopolitics, novolis-rendering, novolis-simulation, novolis-windows
- Wave 04: novolis-gaming, novolis-markup, novolis-visual
- Wave 05: novolis-blazor, novolis-cad
- Wave 06: novolis-ship

## Non-publishers

- `merglyph`: excluded — Separate product repository; product releases are not part of platform package publication.
- `novolis-apps`: consumer
- `novolis-governance`: consumer
- `novolis-install`: excluded — Deployment/install repository; no Novolis package publishing workflow.
- `novolis-mobile-experience`: consumer
- `novolis-reach`: excluded — Retired library publisher; the product now ships from novolis-apps.
- `novolis-template-dotnet`: excluded — Repository skeleton with no pack solution; does not publish.
- `novolis-templates/src/Novolis.Templates/content/Novolis.Templates.GitHubSolution/build/version.json`: excluded — Version of generated template content, not a platform checkout.
- `novolis-utilities`: consumer
- `novolis-wirefish`: excluded — Redirect repository; the package now ships from novolis-transports.

## Blockers

- Mapped package Novolis.Audio.Voice.Platform.Maui (novolis-audio/src/Novolis.Audio.Voice.Platform.Maui/Novolis.Audio.Voice.Platform.Maui.csproj) is not packable in its CI solution under the evaluated configuration.
- Mapped package Novolis.Cad.Dxf (novolis-cad/src/Novolis.Cad.Dxf/Novolis.Cad.Dxf.csproj) is not packable in its CI solution under the evaluated configuration.
- Mapped package Novolis.Security.OAuth.Client (novolis-security/src/Novolis.Security.OAuth.Client/Novolis.Security.OAuth.Client.csproj) is not packable in its CI solution under the evaluated configuration.
- Mapped package Novolis.Xsd.Peppol (novolis-xsd/src/Novolis.Xsd.Peppol/Novolis.Xsd.Peppol.csproj) is not packable in its CI solution under the evaluated configuration.
- Repository cycle: novolis-io, novolis-messaging, novolis-security, novolis-storage, novolis-testing, novolis-workspaces

## Cycle evidence

- `novolis-io/tests/Novolis.IO.Budget/Novolis.IO.Budget.csproj` → `Novolis.Testing.Budgets` (ci-only-project)
- `novolis-io/src/Novolis.Work.GitHub/Novolis.Work.GitHub.csproj` → `Novolis.Work.Abstractions` (pack-project)
- `novolis-messaging/src/Novolis.Messaging.SecureText/Novolis.Messaging.SecureText.csproj` → `Novolis.Security.SecureText` (pack-project)
- `novolis-messaging/tests/Novolis.Messaging.Unit/Novolis.Messaging.Unit.csproj` → `Novolis.Testing.TUnit` (ci-only-project)
- `novolis-security/src/Novolis.Security.Authentication.Storage/Novolis.Security.Authentication.Storage.csproj` → `Novolis.Storage.Abstractions` (pack-project)
- `novolis-security/tests/Novolis.Security.OAuth.Integration/Novolis.Security.OAuth.Integration.csproj` → `Novolis.Storage.Abstractions` (ci-only-project)
- `novolis-security/tests/Novolis.Security.Unit/Novolis.Security.Unit.csproj` → `Novolis.Testing.Logging` (ci-only-project)
- `novolis-storage/src/Novolis.Storage.Json/Novolis.Storage.Json.csproj` → `Novolis.IO.Workspace` (pack-project)
- `novolis-storage/tests/Novolis.Storage.Unit/Novolis.Storage.Unit.csproj` → `Novolis.IO.Workspace` (ci-only-project)
- `novolis-testing/src/Novolis.Testing.ServiceBus/Novolis.Testing.ServiceBus.csproj` → `Novolis.Messaging.ServiceBus.Abstractions` (pack-project)
- `novolis-testing/tests/Novolis.Testing.Unit/Novolis.Testing.Unit.csproj` → `Novolis.Messaging.ServiceBus.Abstractions` (ci-only-project)
- `novolis-workspaces/src/Novolis.Workspaces.Abstractions/Novolis.Workspaces.Abstractions.csproj` → `Novolis.IO.Workspace.Abstractions` (pack-project)

Unscheduled publishers (cycle members or downstream): novolis-agent, novolis-audio, novolis-avalonia, novolis-chat, novolis-io, novolis-logging, novolis-manuscript, novolis-maui, novolis-messaging, novolis-registry, novolis-security, novolis-storage, novolis-testing, novolis-tools, novolis-transports, novolis-workflow-engine, novolis-workspaces.

Project and framework evidence for each edge is in `waves.json`.
