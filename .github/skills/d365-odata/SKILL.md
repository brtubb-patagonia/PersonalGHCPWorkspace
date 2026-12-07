---
name: d365-odata
description: Read and guarded-write D365FO data through OData using delegated Azure CLI tokens. Use for metadata inspection, ad-hoc queries, and modest CSV imports.
---

# D365 OData — Query and Import

Talks to D365FO's `/data/` OData endpoint using a delegated bearer token from the Azure CLI. No app registration, client secret, Key Vault entry, or browser session is required — it reuses your existing `az login`.

Use this instead of DMF when the volume is modest and you want a fast loop. DMF is still the right tool for large or multi-entity loads (see [When not to use this](#when-not-to-use-this)).

## Requirements

- **PowerShell 7+** — scripts use `-SkipHttpErrorCheck`, which does not exist in Windows PowerShell 5.1. Always launch with `pwsh -File ...`, never `powershell -File ...`. The library fails fast with a clear message if run under 5.1.
- **Azure CLI, signed in** — `az login`. Tokens are acquired per environment automatically.

If a token request fails with `AADSTS50173` or similar, the cached refresh token is stale. Re-authenticate:

```powershell
az login --scope "https://patagonia-uat.sandbox.operations.dynamics.com/.default"
```

A single `az login` usually covers every environment in the same tenant — tokens are issued per resource without re-prompting.

## Environments

Environments live in
[`config/patagonia/d365fo-environments.json`](../../../config/patagonia/d365fo-environments.json).
The registry path is configured in `config/tooling.json`; it contains only base
URLs and metadata, never secrets.

**Production is deliberately not listed.** Keeping it out of the registry means no script in this repo can address it, even if a write guard were bypassed or a policy flag edited. Do not add it.

Every script takes `-Environment <name>`. Omit it to use `defaultEnvironment` (currently `uat`).

```powershell
pwsh -File ".github/skills/d365-odata/list-environments.ps1" -TestConnection
```

The `hosting` field distinguishes environment types, which matters for where metadata and builds live:

| Hosting | Meaning |
|---|---|
| `CHE` | Cloud Hosted Environment — full VM access, `PackagesLocalDirectory` on `K:`, used for X++ builds |
| `UDE` | Unified Developer Environment — no VM access, different dev workflow |
| `MS-hosted sandbox` | Managed tier-2+ sandbox |

### Write policy

Each environment carries a `writePolicy` that the import script enforces:

| Policy | Behaviour |
|---|---|
| `allow` | Writes proceed without extra flags |
| `ask` | Writes require `-ConfirmWrite`; blocked otherwise |
| `deny` | Writes always blocked, even with `-ConfirmWrite` |

`uat` is `ask` — it is shared, so confirm before loading into it. The `deny` policy is retained in the code as a backstop, though the safest control is simply not listing an environment at all.

When adding an environment, fill in `purpose`, `hosting` and `state` honestly — `state` is how we avoid pointing at an empty dev box and drawing wrong conclusions from zero rows.

## Core Commands

### Inspect an entity

Always the first step against an unfamiliar entity — it gives exact field names, EDM types, and key fields.

```powershell
pwsh -File ".github/skills/d365-odata/entity-info.ps1" -Entity ReleasedProductsV2 -Environment uat
```

Accepts either the public entity name or its collection entity-set name.

If the entity is not on the OData endpoint, the script falls back to DMF metadata and distinguishes the two failure modes:

- **Deployed but not public** (exit 3) — reports empty `PublicEntityName` and tells you which properties to set.
- **Not deployed at all** (exit 4).

### Query

```powershell
# Simple top-N
pwsh -File ".github/skills/d365-odata/query.ps1" -Entity ReleasedProductsV2 -Select ItemNumber,ProductType -Top 10

# Filter, cross-company, export
pwsh -File ".github/skills/d365-odata/query.ps1" -Entity ReleasedProductsV2 `
    -Select ItemNumber,ProductType -CrossCompany -All -Format Csv -OutFile tmp\products.csv
```

| Parameter | Purpose |
|---|---|
| `-Select` | Comma-separated fields. Strongly recommended — entities have 100+ columns |
| `-Filter` | Raw OData filter, URL-encoded for you |
| `-Top` / `-All` | `-All` follows `@odata.nextLink` to page through the full set |
| `-CrossCompany` | Query across all legal entities |
| `-Company` | Filter to one `dataAreaId` (applied client-side) |
| `-Format` | `Table` (default), `Json`, `Csv` |
| `-OutFile` | Write results to a file instead of the console |

### Import a CSV

Always dry-run first. `-DryRun` sends nothing and validates columns and types against live metadata.

```powershell
# 1. Preview
pwsh -File ".github/skills/d365-odata/import-csv.ps1" `
    -Entity <EntityName> -Path tmp\import.csv -Environment uat -DryRun

# 2. Insert
pwsh -File ".github/skills/d365-odata/import-csv.ps1" `
    -Entity <EntityName> -Path tmp\import.csv -Environment uat -ConfirmWrite

# 3. Upsert on the entity key, tolerating per-row failures
pwsh -File ".github/skills/d365-odata/import-csv.ps1" `
    -Entity <EntityName> -Path tmp\import.csv -Environment uat `
    -Mode Upsert -ContinueOnError -ErrorFile tmp\failures.csv -ConfirmWrite
```

| Parameter | Purpose |
|---|---|
| `-Mode` | `Insert` (POST) or `Upsert` (PATCH on the key predicate). Upsert requires all key fields in the CSV |
| `-BatchSize` | Operations per `$batch` request, 1–1000. Default 100 |
| `-Company` | Sets `dataAreaId` on every row |
| `-IgnoreColumns` | Silence expected unmapped columns |
| `-Atomic` | One changeset for the whole chunk — all-or-nothing. Default is per-row isolation |
| `-ContinueOnError` | Keep going after failures instead of stopping at the first bad batch |
| `-ErrorFile` | Write failed rows and their D365 messages to CSV |
| `-DryRun` | Validate and print a sample payload; send nothing |

## How batching works

All rows in a chunk go up in **one HTTP request**. By default each operation is wrapped in its **own changeset**, so rows fail independently and one bad record does not roll back the rest — verified against UAT, where a batch returned `200` and `404` for two sub-requests. `-Atomic` puts everything in a single changeset instead, making the chunk transactional.

Failures are reported per row with the D365 inner error message, mapped back to the originating CSV line.

## Type coercion

CSV values are strings; the import script coerces them using the entity's EDM types pulled live from metadata:

| EDM type | Handling |
|---|---|
| `Edm.Int*`, `Edm.Decimal`, `Edm.Double` | Numeric conversion |
| `Edm.Boolean` | Accepts `1/0`, `Yes/No`, `true/false` |
| `Edm.DateTimeOffset` | Normalised to `yyyy-MM-ddTHH:mm:ssZ` |
| `Edm.Date` | Normalised to `yyyy-MM-dd` |
| Enums (e.g. `NoYes`) | Passed through as strings — use the D365 label (`Yes`, `No`) |

Empty CSV cells become `null` and are omitted from the payload, so they are treated as "not supplied" rather than "set to blank".

## Exposing an entity to OData

DMF-only entities are invisible to OData. If `entity-info.ps1` reports an empty `PublicEntityName`, set these on the `AxDataEntityView` in the D365 repo, then rebuild and run a database sync:

```xml
<IsPublic>Yes</IsPublic>
<PublicEntityName>MyEntity</PublicEntityName>
<PublicCollectionName>MyEntities</PublicCollectionName>
```

`DataManagementEnabled` and `IsPublic` are independent — enabling OData does not disturb existing DMF imports, and both routes share the same entity write logic.

## Known Quirks

- **Security is enforced separately from DMF.** An entity can be public and still return `403 User is not authorized to read view <Entity>`. The signed-in user needs the relevant privilege/duty assigned in that environment. A working DMF import does *not* guarantee OData access.
- **Field names are OData public names, not table field names.** `$select=ProductName` fails on `ReleasedProductsV2`; the error names the offending property. Run `entity-info.ps1` first.
- **`/metadata/PublicEntities` returns `Properties` inline** when filtered with `$filter=Name eq '...'`. Adding `$expand=Properties` or using the `(Name='...')` key form returns HTTP 500 — do not "fix" the query by adding `$expand`.
- **`/metadata/DataEntities` lists all entities including non-public ones**, which is how we tell "not deployed" from "not exposed". It does not return field-level detail.
- **Cross-company reads need `cross-company=true`**, otherwise you only see your default legal entity and may wrongly conclude a table is empty.
- **First call to an idle environment is slow** (~1.5–2s) while the AOS warms up; subsequent calls are ~250–500ms.

## When not to use this

Prefer DMF when:

- Loading roughly **10k+ rows** — DMF parallelises server-side; OData writes go row-by-row through entity logic.
- You need **restartability and staging-table inspection** for a long-running load.
- The load spans **many related entities** where DMF sequencing and dependency handling pays off.

OData wins for smaller, repeatable, automatable loads: no entity refresh, no data project setup, no job polling.

## Available Scripts

| Script | Purpose |
|---|---|
| `list-environments.ps1` | List registry entries; `-TestConnection` verifies auth and reachability |
| `entity-info.ps1` | Entity fields, EDM types, keys, and OData exposure diagnostics |
| `query.ps1` | Read-only OData queries with paging, filtering and export |
| `import-csv.ps1` | CSV import via `$batch` with validation, dry-run and per-row errors |
| `lib-d365odata.ps1` | Shared helpers (dot-sourced, not run directly) |
