---
name: snowflake
description: "Access Snowflake via SnowSQL CLI for schema exploration and limited data analysis. Use when asked to inspect Snowflake schemas, list tables/columns/views, run row counts, preview data, or execute a SELECT query against Snowflake."
argument-hint: "Optional: connection name (d365_uat, d365_prod, trove, rl_uat) — ask the user which to use if not specified."
---

# Snowflake Schema & Data Analysis via SnowSQL

All operations are **SELECT-only** — never execute DML (INSERT, UPDATE, DELETE, MERGE) or DDL (CREATE, ALTER, DROP).

---

## Connection Selection

**Named connection profiles are configured in `~/.snowsql/config`** — currently `d365_uat`, `d365_prod`, `trove`, `rl_uat`. Before running any query, ask the user which connection to use if it wasn't specified. Do not assume a default.

```powershell
# Verify available connections (never print the rest of the file - it contains passwords)
Select-String -Path "$env:USERPROFILE\.snowsql\config" -Pattern '^\[connections' | ForEach-Object { $_.Line }
```

Use the chosen connection name for all subsequent commands:
```powershell
snowsql -c <connection_name> -o log_level=CRITICAL -o output_format=psql -o header=true -o timing=false -q "<SQL>"
```

---

## Running Queries

```powershell
# Readable table output
snowsql -c <conn> -o log_level=CRITICAL -o output_format=psql -o header=true -o timing=false -q "<SQL>"

# CSV output (for export/Excel or piping into a parser)
snowsql -c <conn> -o log_level=CRITICAL -o output_format=csv -o header=true -o timing=false -q "<SQL>"
```

### `output_format` values

Use **`psql`** for readable tables and **`csv`** for machine parsing. There is no `table`
value — passing it fails with `Invalid value is specified in config: output_format`, and the
error does not name the offending option, so it is easy to misread as a config-file problem.

Valid: `psql`, `csv`, `json`, `tsv`, `grid`, `fancy_grid`, `plain`, `simple`, `html`,
`orgtbl`, `pipe`, `rst`, `mediawiki`, `latex`.

### Multi-line queries on Windows

PowerShell here-strings do not survive being passed to `-q` reliably. Write the SQL to a
file and use `-f` instead:

```powershell
snowsql -c <conn> -o log_level=CRITICAL -o output_format=csv -o header=true -o timing=false -f query.sql
```

To capture results for further processing, add `-o friendly=false` and redirect to a file —
otherwise the banner and `Goodbye!` footer end up in the output:

```powershell
snowsql -c <conn> -o log_level=CRITICAL -o output_format=csv -o header=true -o timing=false -o friendly=false -f query.sql |
    Out-File -Encoding utf8 results.csv
```

---

## Schema Exploration

```sql
SHOW DATABASES;
SHOW SCHEMAS IN DATABASE <database_name>;
SHOW TABLES IN SCHEMA <database_name>.<schema_name>;
SHOW VIEWS IN SCHEMA <database_name>.<schema_name>;
DESCRIBE TABLE <database_name>.<schema_name>.<table_name>;

-- Table inventory with row counts
SELECT TABLE_NAME, ROW_COUNT, ROUND(BYTES/1024/1024,2) AS SIZE_MB, LAST_ALTERED
FROM <database_name>.INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = '<SCHEMA_NAME>'
ORDER BY ROW_COUNT DESC NULLS LAST;
```

---

## Data Sampling

```sql
SELECT COUNT(*) AS row_count FROM <table>;
SELECT * FROM <table> LIMIT 20;
SELECT * FROM <table> SAMPLE (200 ROWS);  -- avoids full scan on large tables
```

---

## Safety Rules

1. **SELECT only.** Refuse any query containing `INSERT`, `UPDATE`, `DELETE`, `MERGE`, `CREATE`, `ALTER`, `DROP`, `TRUNCATE`, or `COPY INTO`.
2. **Always add LIMIT** when not specified — default to `LIMIT 1000`.
3. **Prefer SAMPLE** for exploratory queries on tables with ROW_COUNT > 1M.
4. **Never display passwords** — mask credentials if a user pastes a connection string.
5. **Warehouse suspended** — tell the user and ask before resuming.

---

## Workflow

1. **Ask which connection to use** if not provided (`d365_uat`, `d365_prod`, `trove`, `rl_uat`).
2. **Identify the target** — ask for database.schema.table if not given; use `SHOW` commands to navigate.
3. **Show the SQL** before running so the user can review.
4. **Run via PowerShell** using the query pattern above.
5. **Summarize findings** in plain language after showing raw output.
