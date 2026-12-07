---
name: d365-byod-sql
description: Query a D365 Finance and Operations Bring Your Own Database (BYOD/BYODB) Azure SQL database using a single connection-string environment variable. Use for schema exploration, entity export checks, and ad-hoc read-only queries.
---

# D365 BYOD/BYODB SQL

Connects to the D365 Finance and Operations Bring Your Own Database (BYOD, also called BYODB)
through `sqlcmd`. The query wrapper is read-only and is the required entry point for ad-hoc
queries.

## Auth & Configuration

Set one Windows user environment variable:

| Variable | Purpose |
|---|---|
| `D365_BYOD_CONNECTION_STRING` | Complete SQL Server connection string supplied for the BYOD database |

Use Windows **Environment Variables** to set the value, then restart VS Code. The value must
remain on the local machine; **never paste it into chat or commit it**. A typical ADO.NET value
contains `Server`, `Initial Catalog`, `User ID`, and `Password` entries, but exact keywords and
values come from the connection details provided by the database owner.

The wrapper parses the connection string itself. It does not require separate server, database,
user, or password variables, and it passes the password to `sqlcmd` through `SQLCMDPASSWORD`
rather than placing it on the command line.

## Core Commands

Run a read-only query:

```powershell
powershell -File ".github/skills/d365-byod-sql/run-query.ps1" -Query "SELECT TOP 10 * FROM INFORMATION_SCHEMA.TABLES"
```

Check the connection:

```powershell
powershell -File ".github/skills/d365-byod-sql/run-query.ps1" -Query "SELECT 1 AS Connected"
```

| Parameter | Purpose |
|---|---|
| `-Query` | Required read-only T-SQL statement |
| `-Csv` | Emit comma-separated output instead of aligned columns |
| `-QueryTimeout` | Query timeout in seconds; defaults to 60 |

`-Csv` does not quote values, so fields containing commas can be split incorrectly. Keep the
default output or concatenate a safe separator for those result sets.

## Schema Exploration

### List tables and views

```sql
SELECT TABLE_SCHEMA, TABLE_NAME, TABLE_TYPE
FROM INFORMATION_SCHEMA.TABLES
ORDER BY TABLE_SCHEMA, TABLE_NAME
```

### List columns for an exported entity

```sql
SELECT COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'EntityTableName'
ORDER BY ORDINAL_POSITION
```

### Inspect a view definition

```sql
SELECT OBJECT_DEFINITION(OBJECT_ID('schema.ViewName')) AS ViewDefinition
```

### Estimate a large table's row count

```sql
SELECT SUM(row_count) AS ApproximateRowCount
FROM sys.dm_db_partition_stats
WHERE object_id = OBJECT_ID('schema.TableName')
  AND index_id < 2
```

## Safety and Known Quirks

- The wrapper blocks write and administrative T-SQL. Use the BYOD database's approved data
  export or deployment process for schema and data changes.
- Add `TOP` and focused predicates when querying populated entity tables. BYOD datasets can be
  large.
- BYOD table names and staging frequency depend on the D365 data-entity export configuration;
  verify the current export entity and publication status in D365 before interpreting missing or
  stale data.
- `SET NOCOUNT ON;` suppresses the extra row-count output from `sqlcmd`.
- The skill expects a standard SQL/Azure SQL ADO.NET connection string. If it uses a different
  provider format, normalize it with the database owner before setting the variable; do not
  expose the connection string in chat.
- On authentication or firewall errors, ask the user to verify the local variable, BYOD SQL
  firewall rules, and whether the supplied SQL login is active, then restart VS Code after any
  environment-variable change.
