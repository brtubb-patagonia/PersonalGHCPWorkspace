---
name: d365-uat-sql
description: Query the D365FO UAT AXDB (Azure SQL) read-only using sqlcmd. Use for schema exploration, table inspection, and ad-hoc data queries against the UAT Finance and Operations database.
---

# D365 UAT SQL — AXDB Read-Only

Connects to the D365FO UAT sandbox database (`AXDB`) via `sqlcmd`. Read-only: the wrapper script
rejects anything that is not a `SELECT`.

UAT only. Production is deliberately unreachable from this repo, consistent with
[`config/patagonia/d365fo-environments.json`](../../../config/patagonia/d365fo-environments.json).

## Auth & Config

Connection details come from just-in-time (JIT) database access, requested through the environment
admin UI. JIT grants are short-lived and tied to the IP you requested from, so these values change
regularly.

| Variable | Purpose |
|---|---|
| `D365_UAT_SQL_SERVER` | Azure SQL server hostname (e.g. `xxx.database.windows.net`) |
| `D365_UAT_SQL_DATABASE` | Database name from the JIT grant — a generated name like `db_d365opsprod_patagoniauat_ax_20260910_...`, **not** `AXDB` |
| `D365_UAT_SQL_USER` | JIT SQL login username (looks like `JIT-Brian-T-85gz2kgv`) |
| `D365_UAT_SQL_PASSWORD` | JIT SQL login password |

Every JIT grant issues a **new** database name, username and password — all four values change on
each refresh, not just the password.

Set them as Windows user environment variables (requires a VS Code restart to take effect), or put
them in a git-ignored `creds.local` next to this file, which the script reads first and which needs
no restart:

```
D365_UAT_SQL_SERVER=xxx.database.windows.net
D365_UAT_SQL_DATABASE=db_d365opsprod_patagoniauat_ax_...
D365_UAT_SQL_USER=JIT-...
D365_UAT_SQL_PASSWORD=...
```

**Never paste credential values into chat.** Edit the file or set the variables yourself.

When a JIT grant expires the script says so explicitly — request a new one and update the values.

## Core Commands

```powershell
powershell -File ".github/skills/d365-uat-sql/run-query.ps1" -Query "SELECT TOP 10 ITEMID, DATAAREAID FROM INVENTTABLE WITH (NOLOCK)"
```

| Parameter | Purpose |
|---|---|
| `-Query` | The SELECT statement to run |
| `-Csv` | Comma-separated output instead of the default aligned columns |
| `-QueryTimeout` | Seconds before the query is cancelled (default 60) |

`-Csv` does **not** quote values, so fields containing commas (many company and product names do)
will split across columns. For data like that, keep the default aligned output, or have SQL emit a
safe separator: `SELECT ID + '|' + NAME ...`.

Connection check:

```powershell
powershell -File ".github/skills/d365-uat-sql/run-query.ps1" -Query "SELECT 1"
```

## Schema Exploration Queries

### Find tables by name

```sql
SELECT TABLE_SCHEMA, TABLE_NAME FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_NAME LIKE '%PATWW%' ORDER BY TABLE_NAME
```

### Columns for a table

```sql
SELECT COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'INVENTTABLE' ORDER BY ORDINAL_POSITION
```

### View definition

```sql
SELECT OBJECT_DEFINITION(OBJECT_ID('dbo.ViewName'))
```

### Row count without scanning

```sql
SELECT SUM(row_count) FROM sys.dm_db_partition_stats
WHERE object_id = OBJECT_ID('INVENTTRANS') AND index_id < 2
```

## Known Quirks

- **UAT is shared and live.** Always use `WITH (NOLOCK)` and a `TOP` clause. The largest tables here
  are enormous — `GENERALJOURNALACCOUNTENTRY` is ~462M rows, `INVENTTRANSPOSTING` ~324M — so an
  unbounded scan will affect other testers.
- **The JIT login is not itself read-only** — it can write. The read-only guarantee here comes from
  `run-query.ps1`, so query through the script rather than calling `sqlcmd` directly.
- **Legal entity filtering**: `DATAAREAID` values are numeric company codes, not letter codes.
  Supply the legal entity required by the task. Filtering is mandatory for
  cross-company business tables.
- **Row counts**: use `sys.dm_db_partition_stats` rather than `COUNT(*)` on large tables:
  ```sql
  SELECT SUM(row_count) FROM sys.dm_db_partition_stats
  WHERE object_id = OBJECT_ID('INVENTTRANS') AND index_id < 2
  ```
- **Enum columns are integers.** The DB stores the ordinal, not the label; resolve enum values
  against the AOT metadata, not the database.
- **Encrypted string fields cannot be read from SQL.** They decrypt only through the AOS — see
  [the serialId sync handoff](../../../specs/222134-returns/231467-serialid-sync-technical-handoff.md).
- Table names match AOT table names; `RECID` is the surrogate key and `RECVERSION` is the
  optimistic-concurrency stamp, not a business version.
- `sqlcmd` prints a row count by default; prepend `SET NOCOUNT ON;` to suppress it.
