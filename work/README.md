# Work ledger

Optional ledger for cross-repo intent against the **whole checkout**. Footprint and
downstream hosts are computed from git status and the package dependency graph.

Agents, LLMs, and ordinary Cursor sessions do **not** need an active work item.
Use this when you want a tracked item; skip it when you do not.

| Path | Role |
|------|------|
| `active.json` | Pointer to the open work item id (when you choose to use one) |
| `items/*.json` | One document per work item |
| `hooks/` | Optional PowerShell helpers that call `novolis-work` — not installed as Cursor gates |

```powershell
dotnet run --project d:\novolis\novolis-tools\src\Novolis.Work.Tool\Novolis.Work.Tool.csproj -p:NovolisUseProjectReferences=true -- open --title "…" --slug … --outcome "…"
dotnet run --project d:\novolis\novolis-tools\src\Novolis.Work.Tool\Novolis.Work.Tool.csproj -p:NovolisUseProjectReferences=true -- status
dotnet run --project d:\novolis\novolis-tools\src\Novolis.Work.Tool\Novolis.Work.Tool.csproj -p:NovolisUseProjectReferences=true -- footprint
dotnet run --project d:\novolis\novolis-tools\src\Novolis.Work.Tool\Novolis.Work.Tool.csproj -p:NovolisUseProjectReferences=true -- impact
```

GitHub Issues and Discussions for platform work stay on `novolis-governance` only.
