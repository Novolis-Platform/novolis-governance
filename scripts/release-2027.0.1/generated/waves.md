# 2027.0.1 publication order

- Wave 01: novolis-analyzers, novolis-aspire, novolis-astro, novolis-codegen, novolis-commands, novolis-economy, novolis-http, novolis-inference, novolis-inspection, novolis-language, novolis-mapping, novolis-math, novolis-msbuild, novolis-scheduling, novolis-scripting, novolis-smoketest, novolis-templates, novolis-video
- Wave 02: novolis-civics, novolis-machinelearning, novolis-modeling, novolis-pdf, novolis-physics, novolis-raylib, novolis-silk, novolis-time, novolis-xsd
- Wave 03: novolis-documents, novolis-geopolitics, novolis-rendering, novolis-simulation, novolis-windows
- Wave 04: novolis-gaming, novolis-markup, novolis-visual
- Wave 05: novolis-blazor, novolis-cad
- Wave 06: novolis-ship
- Wave 07: novolis-testing
- Wave 08: novolis-io
- Wave 09: novolis-registry, novolis-storage, novolis-workspaces
- Wave 10: novolis-security
- Wave 11: novolis-messaging
- Wave 12: novolis-chat, novolis-transports, novolis-workflow-engine
- Wave 13: novolis-logging, novolis-manuscript, novolis-maui
- Wave 14: novolis-agent, novolis-audio
- Wave 15: novolis-avalonia, novolis-tools

## Non-publishers

- `merglyph`: excluded — Separate product repository; product releases are not part of platform package publication.
- `novolis-apps`: consumer
- `novolis-governance`: consumer
- `novolis-install`: excluded — Deployment/install repository; no Novolis package publishing workflow.
- `novolis-lab`: consumer
- `novolis-mobile-experience`: consumer
- `novolis-template-dotnet`: excluded — Repository skeleton with no pack solution; does not publish.
- `novolis-templates/src/Novolis.Templates/content/Novolis.Templates.GitHubSolution/build/version.json`: excluded — Version of generated template content, not a platform checkout.
- `novolis-utilities`: consumer
- `novolis-wirefish`: excluded — Redirect repository; the package now ships from novolis-messaging.

## Blockers

None.

## Cycle evidence


Project and framework evidence for each edge is in `waves.json`.
