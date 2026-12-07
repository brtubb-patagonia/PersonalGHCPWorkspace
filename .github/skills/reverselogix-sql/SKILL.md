---
name: reverselogix-sql
description: Query the ReverseLogix Azure SQL database using sqlcmd. Use for schema exploration, view inspection, and ad-hoc data queries against the ReverseLogix reverse logistics platform database.
---

# ReverseLogix SQL — Azure SQL Database

Connects to the ReverseLogix Azure SQL database via `sqlcmd`. Use for schema exploration and data queries.

## Auth & Config

All connection details are stored as Windows user environment variables. These must be set before Claude Code starts.

| Variable | Purpose |
|---|---|
| `REVERSELOGIX_SERVER` | Azure SQL server hostname (e.g. `yourserver.database.windows.net`) |
| `REVERSELOGIX_DATABASE` | Database name |
| `REVERSELOGIX_USER` | SQL login username |
| `REVERSELOGIX_PASSWORD` | SQL login password |

If commands return auth errors, ask the user to verify the variables are set and restart Claude Code.

## Core Commands

### Run a query (Bash)

```bash
sqlcmd -S "$REVERSELOGIX_SERVER" -d "$REVERSELOGIX_DATABASE" -U "$REVERSELOGIX_USER" -P "$REVERSELOGIX_PASSWORD" -Q "SELECT 1"
```

Useful flags:
- `-W` - strip trailing whitespace from columns
- `-s","` - use comma as column separator (CSV-style output)
- `-h-1` - suppress column headers
- `-b` - exit with error code on SQL error (good for scripting)

### Run a query (PowerShell)

```powershell
sqlcmd -S $env:REVERSELOGIX_SERVER -d $env:REVERSELOGIX_DATABASE -U $env:REVERSELOGIX_USER -P $env:REVERSELOGIX_PASSWORD -Q "SELECT 1"
```

## Schema Exploration Queries

### List all views

```sql
SELECT TABLE_SCHEMA, TABLE_NAME
FROM INFORMATION_SCHEMA.VIEWS
ORDER BY TABLE_SCHEMA, TABLE_NAME
```

### List all tables

```sql
SELECT TABLE_SCHEMA, TABLE_NAME, TABLE_TYPE
FROM INFORMATION_SCHEMA.TABLES
ORDER BY TABLE_SCHEMA, TABLE_NAME
```

### View columns for a specific object

```sql
SELECT COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_NAME = 'YourViewOrTableName'
ORDER BY ORDINAL_POSITION
```

### Get view definition

```sql
SELECT OBJECT_DEFINITION(OBJECT_ID('schema.ViewName'))
```

### Row count for a table or view

```sql
SELECT COUNT(*) FROM schema.ViewOrTableName
```

## Available Scripts

| Script | Purpose | Usage |
|---|---|---|
| `run-query.ps1` | Run any SQL query and display results | `powershell -File ".github/skills/reverselogix-sql/run-query.ps1" -Query "SELECT TOP 5 * FROM v_Orders"` |

## Known Quirks

- Azure SQL requires the full server hostname including `.database.windows.net`
- `sqlcmd` output includes row count by default; suppress with `SET NOCOUNT ON;` prepended to the query
- Wide result sets wrap in terminal output; pipe to a file or use `-W -s","` for cleaner output
