---
name: sharepoint-m365
description: Access SharePoint and OneDrive through the Microsoft Graph PowerShell SDK using the active tooling profile.
---

# SharePoint - Microsoft Graph PowerShell SDK

Run `verify-auth.ps1` before use. A tenant can require admin consent for the
Microsoft Graph PowerShell application; do not repeatedly clear the cache or
attempt to bypass a Conditional Access denial.

This project uses the Microsoft Graph PowerShell SDK (`Microsoft.Graph.Sites`, `Microsoft.Graph.Files`) to access SharePoint. It uses Microsoft's own first-party app - no custom app registration required.

Requires **PowerShell 7** (`pwsh`). Install once inside a `pwsh` session:

```powershell
Install-Module Microsoft.Graph.Sites, Microsoft.Graph.Files -Scope CurrentUser -Force
```

## Available Scripts

| Script | Purpose | Usage |
|---|---|---|
| `install-msgraph.ps1` | One-time module install - installs Microsoft.Graph.Sites and Microsoft.Graph.Files | `pwsh -File ".github/skills/sharepoint-m365/install-msgraph.ps1"` |
| `verify-auth.ps1` | Check whether the cached Graph token is still valid - run this FIRST if anything fails | `pwsh -File ".github/skills/sharepoint-m365/verify-auth.ps1"` |
| `reconnect-auth.ps1` | Re-consent SharePoint scopes. Backs up the token cache and restores it on failure. **Must run in a real console window** - see Auth Pitfalls | `Start-Process pwsh -ArgumentList '-NoProfile','-NoExit','-File','.github/skills/sharepoint-m365/reconnect-auth.ps1'` |
| `fetch-doc-as-markdown.ps1` | Download a SharePoint Word document (.docx) by URL and convert to markdown | `pwsh -File ".github/skills/sharepoint-m365/fetch-doc-as-markdown.ps1" -Url {sharepoint-url} -OutFile {path}` |

Prefer reusing these scripts over generating new ad hoc ones. `fetch-doc-as-markdown.ps1` handles both sharing-token resolution and the IT Development drive fallback automatically.

## Auth

Connect interactively once (browser/SSO - satisfies Patagonia CAP). The MSAL token cache persists to disk, so subsequent `pwsh -File` runs reconnect silently:

```powershell
Connect-MgGraph -Scopes "Sites.Read.All","Files.Read.All"
```

All scripts must call `Connect-MgGraph -NoWelcome` at the top - each new `pwsh` process needs to reconnect, but it will do so silently using the cached token.

> **Never re-run `Connect-MgGraph -Scopes ...` with additional scopes on a working setup.** See Known Quirks - it destroys the cached token and access cannot be restored without admin approval.

## Core Operations

All commands must be in a `.ps1` file run via `pwsh -File`. Never use `pwsh -Command` with multi-line scripts - bash eats `$` variable references.

### Get site ID

```powershell
. ".\scripts\lib-config.ps1"
$profile = Get-PersonalToolingProfile
Connect-MgGraph -NoWelcome -ErrorAction SilentlyContinue
$site = Get-MgSite -SiteId $profile.sharePoint.siteAddress
Write-Host $site.Id
```

### List drives on a site

```powershell
Connect-MgGraph -NoWelcome -ErrorAction SilentlyContinue
$drives = Get-MgSiteDrive -SiteId "<site-id>"
$drives | Select-Object Id, Name | ConvertTo-Json
```

### Search for a file by name

```powershell
Connect-MgGraph -NoWelcome -ErrorAction SilentlyContinue
$results = Invoke-MgGraphRequest -Method GET "https://graph.microsoft.com/v1.0/drives/<drive-id>/root/search(q='<search term>')"
$results.value | Select-Object name, id, webUrl | ConvertTo-Json
```

### Download a file by drive item ID

```powershell
Connect-MgGraph -NoWelcome -ErrorAction SilentlyContinue
Get-MgDriveItemContent -DriveId "<drive-id>" -DriveItemId "<item-id>" -OutFile "tmp/<filename>"
```

### List root contents of a drive

```powershell
Connect-MgGraph -NoWelcome -ErrorAction SilentlyContinue
Get-MgDriveItemChild -DriveId "<drive-id>" -DriveItemId "root" | Select-Object Name, Id | ConvertTo-Json
```

## Profile Configuration

| Setting | Value |
|---------|-------|
| Config | `config/tooling.json` |
| Default profile | `patagonia` |
| Site and drive defaults | `profiles.patagonia.sharePoint` |

Scripts load the configured site address and fallback drive automatically.
When writing a one-off command, dot-source `scripts/lib-config.ps1` rather than
duplicating those values.

## Known Quirks

- **Requires PowerShell 7 (`pwsh`)** - the module does not load in Windows PowerShell 5. Use `pwsh -File` not `powershell -File`.
- **MSAL cache persists silently** - after one interactive `Connect-MgGraph`, subsequent scripts reconnect without a browser prompt using the cached token. **This cache is fragile - see Auth Pitfalls below before running any `Connect-MgGraph -Scopes` command.**
- **Always call `Connect-MgGraph -NoWelcome` at top of every script** - each new `pwsh` process starts unauthenticated.
- **Always use script files** - never `pwsh -Command "..."` with multi-line scripts; bash eats `$` variables. Write to a `.ps1` file and call `pwsh -File`.
- **az CLI token does not have SharePoint scopes** - `az account get-access-token --resource https://graph.microsoft.com` returns a token that only has `User.ReadWrite.All`. Use `Connect-MgGraph` instead.
- **SharePoint REST API (`/_api/`) returns 401** from Patagonia - Conditional Access Policy blocks token-based SharePoint REST access. Use Graph API only.
- **Use the configured site address.** The SharePoint colon syntax is part of
  the value stored in `profiles.<name>.sharePoint.siteAddress`.
- **Read Windows user env vars with `[System.Environment]::GetEnvironmentVariable('VAR', 'User')`** - `$env:VAR` only reads process-level vars.

## Auth Pitfalls - Read Before Touching Connect-MgGraph

These were learned the hard way (2026-09-02) and cost a full outage of this skill.

- **Requesting extra scopes DESTROYS the working token cache.** `Connect-MgGraph -Scopes` is *not* incremental. It discards the existing cached token **first**, then attempts fresh consent. If that consent fails - CA block, revoked grant, admin-approval requirement - you are left with **no** token and no way back except admin approval. The disk cache (`~\.graph`) is deleted outright.
- **A working cached token can outlive the underlying grant.** The refresh token kept working long after tenant consent for Microsoft Graph PowerShell had been revoked. Everything looked fine until the cache was cleared, at which point re-consent hit the admin approval wall. **Assume the cache is the only thing keeping this skill alive.**
- **Before any auth experiment, back up the cache:** `Copy-Item ~\.graph ~\.graph.bak -Recurse -Force`. Restore with `Copy-Item ~\.graph.bak ~\.graph -Recurse -Force` if consent fails.
- **Device-code auth (`-UseDeviceAuthentication`) is blocked by Patagonia Conditional Access.** Sign-in succeeds, then fails with **AADSTS53003** ("You cannot access this right now"). Do not use it.
- **Interactive browser consent cannot be driven from the agent shell.** `Connect-MgGraph` from a headless/embedded terminal fails with `InteractiveBrowserCredential authentication failed: A window handle must be configured` (WAM needs a real window). Launch a real console instead: `Start-Process pwsh -ArgumentList '-NoProfile','-NoExit','-File','<script>'` and have the user complete sign-in there.
- **New consent requires admin approval in this tenant.** Microsoft Graph PowerShell (app id `14d82eec-204b-4c2f-b7e8-296a70dab67e`) is not user-consentable. The browser shows "Approval required" with a justification box, which files a HelpDesk request. Expect days, not minutes.
- **`Mail.Read` and `Chat.Read` are NOT granted.** Outlook mail (`/me/messages`) and Teams chats (`/me/chats`) both return **403 Forbidden**. This skill covers SharePoint/OneDrive files only. Do not promise mail or chat search without a fresh admin grant.
