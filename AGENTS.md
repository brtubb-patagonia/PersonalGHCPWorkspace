# Personal GitHub Copilot Workspace

This repository is a personal, project-neutral home for reusable Copilot skills,
CLI access patterns, and environment configuration. It is not a production-code
repository and does not replace the repositories that own individual systems.

## Scope

Keep here:

- Reusable skills and read/write safety patterns
- Shared non-secret environment metadata
- MCP and CLI setup documentation
- Small verification and helper scripts
- Cross-project operating guidance

Keep project-specific reports, incident data, implementation code, architecture
artifacts, and generated datasets in the owning project or system repository.

## Configuration

Shared, non-secret defaults live in `config/tooling.json`. D365FO environment
metadata lives in `config/patagonia/d365fo-environments.json`. Override the
active tooling profile with `PERSONAL_TOOLING_PROFILE`, or point to a different
registry with `PERSONAL_TOOLING_CONFIG`.

The `patagonia` profile is the default because the Snowflake, D365, ADO,
Confluence, Microsoft 365, and App Insights access described here is shared
across personal projects.

## Skills

- `ado-cli`: Azure DevOps work-item access and REST patterns
- `app-insights`: Read-only D365FO KQL queries
- `ax-form`: Deterministic D365FO form metadata changes through `patd365`
- `confluence-api`: Confluence Cloud reads and writes
- `d365-byod-sql`: Read-only D365FO BYOD/BYODB queries
- `d365-development`: CHE/UDE source layout and custom-versus-OOB ownership
- `d365-odata`: D365FO OData metadata, reads, and guarded CSV writes
- `d365-uat-sql`: Read-only D365FO UAT database queries
- `m365-graph`: Read-only Microsoft Graph access
- `msagent-cli`: Copilot Studio agent projects, deployments, connections, and guarded publishing through `msagent`
- `reverselogix-sql`: ReverseLogix schema and data queries
- `sharepoint-m365`: SharePoint/OneDrive access through Microsoft Graph
- `snowflake`: Read-only SnowSQL schema exploration and analysis

Project-specific skills belong in the project repository unless they are
genuinely reusable across several projects.

## D365FO Source Layout

Do not treat every D365 model visible on disk as source-controlled custom code.

- On **UDE**, Microsoft OOB models live outside the Git checkout in the
  `%LOCALAPPDATA%\Microsoft\Dynamics365` runtime/configuration layout. Custom
  and ISV source remains in the D365 repository's
  `PackagesLocalDirectory`.
- On **CHE**, OOB and custom/ISV models can coexist in
  `K:\AosService\PackagesLocalDirectory`, but the repository `.gitignore`
  distinguishes source-controlled models from Microsoft OOB models.
- `PatExtensions` is the primary Patagonia customization model. Extend OOB
  objects from it rather than editing Microsoft base objects.
- Determine UDE versus CHE with `Get-D365DevelopmentMode -Required`. It uses
  `HKLM\SOFTWARE\Microsoft\Dynamics\AX\Development\CompatibilityMode` when
  present (`0 = UDE`, `1 = CHE`), then falls back to the current UDE
  `CurrentMetadataConfig` and matching `FrameworkDirectory` under
  `HKCU\SOFTWARE\Microsoft\Dynamics\AX7\Development\Configurations`. Do not
  infer the mode from a folder name alone.

Invoke `d365-development` before D365FO implementation work, then follow the
owning D365 repository's current `CLAUDE.md` and local skills.

## Safety

- Never place passwords, tokens, connection strings, private keys, browser
  session files, or token caches in this repository.
- Keep credential values in Windows user environment variables or the external
  tool's managed cache. Never ask a user to paste a secret into chat.
- Prefer read-only operations. Require an explicit confirmation flag for writes.
- Respect each D365 environment's `writePolicy`; production is not registered.
- Bound production and warehouse queries with time ranges, `TOP`, `LIMIT`, or
  focused predicates.
- Do not silently broaden a query, retry an auth failure, or bypass Conditional
  Access or tenant policy.
- Store temporary downloads and query output under `tmp/`; that directory is
  ignored by Git.

## Working with Other Repositories

Resolve local repository locations from `personal.code-workspace`. Before
implementation work in another repository, read that repository's own agent
instructions and available skills.

