# Documentation

| Folder | Holds |
|---|---|
| [`domains/`](domains/) | Current behaviour and ownership, one page per area. Start from [index.md](../index.md) |
| [`architecture/`](architecture/) | Standing decisions (ADRs), policies and runbooks |
| [`api/`](api/) | The generated API contract, `openapi.json` |
| [`../planning/`](../planning/) | Plans, audits and delivery records: history, not always current behaviour |
| `features/`, `migrations/`, `planning/`, `guides/` | Early-2026 records, mostly out of date. Don't rely on them |

[Data retention](data-retention.md) and the [BigQuery export](bigquery-export.md) are current operational guides.

Update a domain page when a rule or owner changes, replacing text rather than adding history. New plans go in the
top-level `planning/`. Rules for contributors and agents are in [AGENTS.md](../AGENTS.md).
