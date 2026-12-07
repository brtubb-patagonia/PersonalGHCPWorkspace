---
name: ado-cli
description: Use the Azure DevOps CLI and REST API to query or update work items in the configured Patagonia project. Prefer this skill over ADO MCP tools.
---

# Azure DevOps CLI

Use `az boards` for work-item operations. The active organization and project
live in `config/tooling.json`; the `patagonia` profile currently targets the
`D365` project.

## Authentication

Use a PAT stored in the Windows user environment variable
`AZURE_DEVOPS_EXT_PAT`. Do not place it in this repository or chat.

Configure local defaults:

```powershell
. ".\scripts\lib-config.ps1"
$profile = Get-PersonalToolingProfile
$ado = $profile.azureDevOps
az devops configure --defaults "organization=$($ado.organization)" "project=$($ado.project)"
```

Work-item reads and writes require Work Items scope. Pull-request lookups also
require Code (Read).

## Core Commands

Fetch a work item:

```powershell
az boards work-item show --id <id> --org $ado.organization
```

Do not combine `--fields` with `--expand`. Do not pass `--project` to
`work-item show`.

Run a flat WIQL query:

```powershell
az boards query --wiql "SELECT [System.Id], [System.Title], [System.State] FROM WorkItems WHERE [System.TeamProject] = '$($ado.project)' AND [System.Parent] = <id>" --org $ado.organization
```

Update a work item:

```powershell
az boards work-item update --id <id> --state "Committed" --org $ado.organization
```

## REST Operations

Use PowerShell `Invoke-RestMethod` when `az boards` lacks an operation, such as
comments or expanded relations. Build the Basic authentication header from the
user environment variable:

```powershell
$pat = [System.Environment]::GetEnvironmentVariable('AZURE_DEVOPS_EXT_PAT', 'User')
$headers = @{
    Authorization = 'Basic ' + [Convert]::ToBase64String(
        [Text.Encoding]::ASCII.GetBytes(':' + $pat)
    )
}
$ado = (Get-PersonalToolingProfile).azureDevOps
```

Read comments:

```powershell
$id = 123456
$url = "$($ado.organization)/$($ado.project)/_apis/wit/workItems/$id/comments?api-version=7.1-preview.3"
$result = Invoke-RestMethod -Uri $url -Headers $headers
```

To find pull requests linked to a work item, request `$expand=relations` and
match `ArtifactLink` relations. Resolve the owning project from the repository
before requesting the pull request.

## Safety

- Ask before updating or transitioning a work item.
- Use narrow WIQL predicates and explicit IDs.
- Run independent queries in parallel when the operation permits it.
- Do not print the PAT or an authorization header.
- Treat an empty work-item result separately from an authentication error.

## Known Quirks

- `--fields` and `--expand` cannot be used together on `work-item show`.
- `--project D365` is not accepted by every `work-item show` invocation.
- Pull-request API calls require Code (Read), even when work-item access works.
- Windows PowerShell does not have `/dev/stdin`; use a `.ps1` file for JSON or
  multi-line REST work.

