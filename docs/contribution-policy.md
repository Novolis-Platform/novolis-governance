# Contribution policy

- **Maintainers and agents:** commit on `main` and push directly. Do not open pull requests for ordinary Novolis-Platform work; merge CI (`merge.yml`) publishes packages.
- **External contributors:** fork PRs welcome; fork PRs are unprivileged (build/test only via `pull-request.yml`).
- Maintainers trigger publish and release flows (merge/release workflows).
- **Optional cross-repo work items** may live in [`novolis-governance/work`](../work/README.md) (`novolis-work`). They are a ledger for when you want one; agents and LLMs are not required to open or hold an active item. Do not open Issues or Discussions on library, tools, utilities, apps, or lab repositories for platform work — those surfaces stay off outside `novolis-governance`.
- Generated files must be clearly marked.
- **Libraries vs tools:** domain algorithms live in packages; CLIs and file tools are shallow wrappers — see [library-vs-cli.md](library-vs-cli.md).
- **Avalonia composition:** Layout shell → Controls atoms → domain panels → apps — see [avalonia-composition-grain.md](avalonia-composition-grain.md).
