# Setup

## 1. Local workspace

Copy the workspace template and fill in the repositories that are relevant on
this machine:

```powershell
Copy-Item personal.code-workspace.template personal.code-workspace
```

The resolved `personal.code-workspace` is ignored because local paths vary by
machine.

## 2. Configuration

`config/tooling.json` contains non-secret organization and service defaults.
The `patagonia` profile is selected by default. Confluence fetches default to
the user's personal space `~598473881`; supply a project space explicitly when
working on a project page.

Optional user environment variables:

```text
PERSONAL_TOOLING_PROFILE=patagonia
PERSONAL_TOOLING_CONFIG=C:\path\to\alternate-tooling.json
APPINSIGHTS_AZURE_CONFIG_DIR=%USERPROFILE%\.azure-t1
```

## 3. Azure DevOps

Set `AZURE_DEVOPS_EXT_PAT` as a Windows user environment variable. The PAT must
exist outside this repository.

Configure defaults:

```powershell
az devops configure --defaults organization=https://dev.azure.com/Patagonia project=D365
```

## 4. Atlassian Confluence

Set these as Windows user environment variables:

- `ATLASSIAN_CLIENT_ID`
- `ATLASSIAN_CLIENT_SECRET`
- `ATLASSIAN_REFRESH_TOKEN`

If the refresh token needs to be initialized:

```powershell
powershell -File ".github\skills\confluence-api\setup-oauth.ps1"
```

## 5. Snowflake

Keep named connection profiles in `%USERPROFILE%\.snowsql\config`. Current
shared profile names are:

- `d365_uat`
- `d365_prod`
- `trove`
- `rl_uat`

Never display or commit the SnowSQL configuration because it can contain
credentials.

## 6. SQL database access

Set the applicable Windows user environment variables:

- `REVERSELOGIX_SERVER`, `REVERSELOGIX_DATABASE`, `REVERSELOGIX_USER`,
  `REVERSELOGIX_PASSWORD`
- `D365_BYOD_CONNECTION_STRING`
- `D365_UAT_SQL_SERVER`, `D365_UAT_SQL_DATABASE`, `D365_UAT_SQL_USER`,
  `D365_UAT_SQL_PASSWORD`

Restart VS Code after changing persistent user environment variables.

## 7. D365FO

The default D365FO profile is `config/patagonia/d365fo-environments.json`.
Production is intentionally absent.

Verify configuration and, optionally, Azure sign-in:

```powershell
pwsh -File ".github\skills\d365-odata\list-environments.ps1"
pwsh -File ".github\skills\d365-odata\list-environments.ps1" -TestConnection
```

The `.claude/settings.json` file points to the local `patd365.exe` and D365
metadata binaries. Update only the local executable paths when those versions
move.

`D365_METADATA_BIN` is the active Dynamics runtime binary location. On UDE it
can be valid while custom source lives separately in the D365 repository's
`PackagesLocalDirectory`. This split is intentional and is documented by the
`d365-development` skill.

Detect the active development mode:

```powershell
. ".\scripts\lib-config.ps1"
Get-D365DevelopmentMode -Required
```

The legacy `CompatibilityMode` value at
`HKLM\SOFTWARE\Microsoft\Dynamics\AX\Development` is used when present:
`0` means UDE and `1` means CHE. Current UDE installs can omit that key. On
those machines the helper instead validates
`HKCU\SOFTWARE\Microsoft\Dynamics\AX7\Development\Configurations`, reading its
selected `CurrentMetadataConfig` JSON and matching `FrameworkDirectory`. The
selected UDE configuration must identify runtime host type `4` and point to an
existing `PackagesLocalDirectory`. If a machine has both legacy `CompatibilityMode`
and UDE-oriented metadata configuration, `CompatibilityMode` wins. This matters
because UDE configuration can remain installed on a CHE.

## 8. D365FO Application Insights

The T1 login is isolated in `%USERPROFILE%\.azure-t1`:

```powershell
$env:AZURE_CONFIG_DIR = "$HOME\.azure-t1"
az login --use-device-code
az extension add -n application-insights
```

## 9. Microsoft 365

WorkIQ is configured in `.vscode/mcp.json`. The CLI fallback skills use the
current user's delegated Microsoft identity and caches; they never store a
password or token in this repository.

## 10. Copilot Studio agents

Install or update the preview `msagent` .NET global tool:

```powershell
dotnet tool install --global --prerelease Microsoft.Agents.Hosting.CLI
# For an existing installation:
dotnet tool update --global --prerelease Microsoft.Agents.Hosting.CLI
```

Ensure `%USERPROFILE%\.dotnet\tools` is on `PATH`, then open a new terminal.
Create a delegated authentication profile and select the intended Power
Platform environment:

```powershell
msagent --version
msagent auth create
msagent env list --json
msagent env select '<environment-id>'
```

The CLI stores account state in its user-managed cache. Never copy that cache,
tokens, or profile credentials into this repository. See the
[`msagent-cli` skill](.github/skills/msagent-cli/SKILL.md) for command usage,
deployment safeguards, connection handling, and testing.

## 11. Verify

Run:

```powershell
msagent --version
msagent auth status --json
powershell -File ".github\skills\confluence-api\test-converters.ps1"
powershell -File "scripts\verify-tooling.ps1"
```

The verification script checks committed configuration, required tools, skill
layout, and script syntax without contacting databases or exposing credentials.

