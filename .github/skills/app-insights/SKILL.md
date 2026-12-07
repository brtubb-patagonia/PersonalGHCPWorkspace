---
name: app-insights
description: Query D365FO Application Insights and Commerce operational telemetry with read-only KQL through Azure CLI.
---

# App Insights - D365FO Telemetry via KQL

Runs read-only KQL against the D365FO Application Insights resources using the Azure CLI, signed in
with your **T1 account** (normal accounts do not have access). KQL cannot modify data, so every query
is safe to run - but keep queries bounded, because prod volume is high.

## Auth & Config

The T1 login lives in its own Azure CLI config folder so it never replaces the normal
`@patagonia.com` login that `ado-cli`, `d365-odata` and `sharepoint-m365` rely on.

One-time setup - **the user runs this** (browser sign-in with MFA; never handle the password):

```powershell
$env:AZURE_CONFIG_DIR = "$HOME\.azure-t1"
az login --use-device-code          # sign in as t1_<name>@patagonia.com
az extension add -n application-insights
```

The script uses `$HOME\.azure-t1` by default. To use another folder, set the
`APPINSIGHTS_AZURE_CONFIG_DIR` user environment variable.

**T1 passwords roll every 30 days.** When that happens the script exits with code `3` and an auth
message - ask the user to re-run `az login --use-device-code` in the T1 config folder. Do not retry.

## Environments

| `-Environment` | Resource | Resource group | Subscription | Who logs here |
|---|---|---|---|---|
| `prod` (default) | `USWSTAIDAX101` | `USWSTRGDAX101` | `Pat-Production` | Prod HQ (Nodetrace) + Commerce (Store Commerce, CSU) |
| `nonprod` | `USWSTAIDAX301` | `USWSTRGDAX301` | `PAT-Dev` | **UAT**, training, uatbackup, UDEs and dev boxes - all mixed |
| `test` | `USWSTAIDAX201` | `USWSTRGDAX201` | `PAT-Staging` | Ad-hoc smoke testing; usually empty |

Because `nonprod` is shared, **always filter by `cloud_RoleName`** to pick the sandbox, e.g.
`https://patagonia-uat.sandbox.operations.dynamics.com/` for UAT.

## Core Commands

```powershell
powershell -File ".github/skills/app-insights/run-query.ps1" -Since 2h -Query 'customEvents | take 10'
```

| Parameter | Purpose |
|---|---|
| `-Query` / `-QueryFile` | KQL text, or a `.kql` file for long queries |
| `-Environment` | `prod` (default), `nonprod`, `test` |
| `-Since` | Look-back window ending now: `30m`, `2h`, `7d` (default `1d`) |
| `-StartTime` / `-EndTime` | Explicit UTC window, e.g. `2026-11-24T18:00:00Z` (overrides `-Since`) |
| `-Csv` / `-Json` | Machine-readable output instead of the default table |
| `-OutFile` | Write results to a CSV file (use for anything over a few hundred rows) |

Wrap `-Query` in **single quotes** in PowerShell so KQL double quotes pass through untouched. The
script hands the query to `az` via a temp file, which avoids PowerShell 5.1's argument-quoting bugs.

Connection check:

```powershell
powershell -File ".github/skills/app-insights/run-query.ps1" -Since 30m -Query 'customEvents | count'
```

All timestamps are **UTC**. Convert to Pacific when reporting.

## Telling HQ and Commerce apart

HQ (Nodetrace) and Commerce (Microsoft's Operational Insights) both write to `USWSTAIDAX101`.
Source: [Operational Insights for Commerce](https://patagonia.atlassian.net/wiki/spaces/PA/pages/2372075562).

| Source | Tables | Filter |
|---|---|---|
| HQ / Nodetrace | `customEvents`, `exceptions` | `cloud_RoleName == "https://patagoniad365.operations.dynamics.com/"` (prod) |
| Commerce devices | `customEvents`, `pageViews` | `cloud_RoleName` is blank; `customDimensions.Application` = `Store Commerce for Windows` / `Android` / `Web` |
| Commerce Scale Unit | `traces`, `exceptions`, `dependencies` | `customDimensions.Application == "Cloud Retail Server"`; `cloud_RoleName` is the scale unit (`scu...-rs`) |

Approximate prod volume per hour: ~120k HQ `customEvents`, ~36k HQ `exceptions`, ~190k Store
Commerce `customEvents`, ~590k CSU `traces`. **Always filter by `name` and `cloud_RoleName` before
summarizing.**

## Example Queries

### Prod database DTU (per 2 minutes)

```kusto
customEvents
| where name == 'patDatabaseLoadMonitoringService_Process'
    and cloud_RoleName == "https://patagoniad365.operations.dynamics.com/"
| extend SQLKey = tostring(customDimensions["SQLKey"])
| where SQLKey == 'DB Load Last 10 min'
| extend DTU = todouble(customDimensions["dtu"]), dtu_instance = todouble(customDimensions["dtu_instance"])
| extend maxDTU = max_of(DTU, dtu_instance)
| summarize avgDTU = round(avg(maxDTU), 1) by bin(timestamp, 2min)
| order by timestamp asc
```

`customDimensions` also carries `avg_cpu_percent`, `avg_data_io_percent`, `avg_log_write_percent`
and `avg_memory_usage_percent`.

### Top HQ exceptions

```kusto
exceptions
| where cloud_RoleName == "https://patagoniad365.operations.dynamics.com/"
| summarize n = count(), lastSeen = max(timestamp) by type, outerMessage
| top 20 by n
```

### Who is logging to an instance

```kusto
union customEvents, exceptions
| summarize n = count(), lastSeen = max(timestamp) by cloud_RoleName
| order by n desc
```

## Known Quirks

- **Telemetry bleed-over.** Nodetrace stores the App Insights key unencrypted, so a prod DB copy
  into a sandbox carries the prod key with it. Sandboxes then log into `USWSTAIDAX101` (seen from
  `patagonia-cutover.sandbox`). Filter on the prod `cloud_RoleName` or you will misattribute errors.
  Fix pending in Nodetrace.
- **`performanceCounters` is empty** - Nodetrace needs an upgrade to emit them. Do not rely on it.
- **`BadArgumentError: The request had some invalid properties`** means a KQL syntax or semantic
  error - the API returns no detail. A common cause is a reserved word used as an alias, e.g.
  `summarize last=max(timestamp)`; use `lastSeen=`. Run the query in the portal Logs blade for the
  exact message.
- **`az` defaults the end time to start + 1 hour.** Passing only `--start-time` silently returns a
  one-hour slice. The script always sends both ends - keep it that way.
- **Scope names are case- and spelling-exact.** Confirm names in the event
  stream before building alerts or joining them to exceptions.
- **Telemetry can contain customer data** (names, emails in exception context). Keep raw results
  local; summarize rather than pasting rows into tickets or Confluence.
