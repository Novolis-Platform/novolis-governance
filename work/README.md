# Work ledger

This directory is the Novolis issue list for cross-repo work.

A work item is an intent recorded against the **whole checkout**. Footprint and
downstream hosts are computed from git status and the package dependency graph.
Library and product repos do not keep a parallel issue tracker for platform work.

| Path | Role |
|------|------|
| `active.json` | Pointer to the open work item id |
| `items/*.json` | One document per work item |

Use `novolis-work` (once published) to open, observe, receipt, and close items.
Do not edit these files by hand after Loop 0 except through that API.
