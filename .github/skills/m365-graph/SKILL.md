---
name: m365-graph
description: Read Outlook email and calendar plus Teams chat and channel messages through delegated Microsoft Graph access using Azure CLI. Use for searching or reading the signed-in user's M365 content and downloading its attachments. Read-only only.
---

# Microsoft 365 Graph - Delegated CLI Access

Use this skill when the user asks about their own Outlook email, calendar, Teams one-to-one/group chats, Teams channel messages, or attachments.

This integration uses Azure CLI (`az`) and the user's delegated Microsoft identity. It does not use application-only access, impersonation, stored passwords, tokens, or secrets in this repository. The Azure CLI token cache is separate from the Microsoft Graph PowerShell cache used by `sharepoint-m365`.

Do not send, move, delete, or modify content with this skill. The helper script rejects non-GET Graph operations.

## Current authentication status

CLI for Microsoft 365 may be unavailable when its published app is not
installed in the tenant. The fallback uses Azure CLI's first-party identity.
The tenant may deny mailbox, calendar, chat, or channel reads if the required
delegated scopes have not been approved. Do not repeatedly log in to bypass a
policy denial; use WorkIQ when it exposes the requested capability or obtain
the required tenant approval.

Run `verify-auth.ps1` before every task:

```powershell
pwsh -File ".github/skills/m365-graph/verify-auth.ps1"
```

If it reports that Azure CLI needs sign-in, launch `reconnect-auth.ps1` in a real console so Microsoft Entra can display the browser sign-in:

```powershell
Start-Process pwsh -ArgumentList '-NoProfile','-NoExit','-File','.github/skills/m365-graph/reconnect-auth.ps1'
```

Patagonia Conditional Access or Entra policy can require admin approval for Microsoft Graph permissions, especially Teams chat and channel message access. The script requests only the delegated Microsoft Graph permissions already preauthorized for the Azure CLI first-party app through `https://graph.microsoft.com/.default`. Do not add individual scopes or work around a denial. The desired mailbox, calendar, and Teams content requires a separate enterprise app approved for the corresponding delegated read permissions.

## Scripts

| Script | Purpose |
|---|---|
| `verify-auth.ps1` | Verify the cached Azure CLI Graph login with a read-only `/me` request |
| `reconnect-auth.ps1` | Start delegated browser sign-in in a real console |
| `graph-read.ps1` | Run a GET-only Graph v1.0/beta request or download binary Graph content |

`graph-read.ps1` accepts only `https://graph.microsoft.com`, rejects SharePoint URLs, and cannot perform POST, PATCH, or DELETE:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" -Url '@graph/me?$select=id,displayName,userPrincipalName'
```

Use `graph-read.ps1` for all Graph reads so access remains GET-only. The endpoints below document the intended operations; they require their listed delegated scopes to be tenant-approved.

## Outlook email

List recent inbox messages:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/messages?$filter=receivedDateTime ge 2026-12-01T00:00:00Z&$select=id,subject,from,receivedDateTime,hasAttachments,bodyPreview&$top=25'
```

Search the user's mailbox and retrieve only useful fields:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/messages?$search="<keyword>"&$select=id,subject,from,toRecipients,receivedDateTime,hasAttachments,bodyPreview&$top=25' `
  -ConsistencyLevel eventual
```

Get a complete message:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/messages/<message-id>?$select=id,subject,from,toRecipients,receivedDateTime,hasAttachments,body'
```

List and download file attachments:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/messages/<message-id>/attachments'

pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/messages/<message-id>/attachments/<attachment-id>/$value' `
  -FilePath 'tmp/<file-name>'
```

The normal delegated permission for message metadata and bodies is `Mail.Read`; `Mail.ReadBasic` may be sufficient for selected list operations but not complete bodies or attachments.

## Outlook calendar

List events in a requested time window:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/calendarView?startDateTime=2026-12-01T00:00:00-08:00&endDateTime=2026-12-08T23:59:59-08:00&$select=id,subject,start,end,location,organizer,isAllDay,isCancelled,webLink'
```

Prefer the time zone explicitly supplied by the user. Use `Calendars.Read` or `Calendars.ReadBasic` depending on the event fields requested.

## Teams one-to-one and group chats

List chats:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/chats?$select=id,topic,chatType,lastUpdatedDateTime'
```

List recent messages in a selected chat:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/chats/<chat-id>/messages?$top=50'
```

List hosted images or files embedded in a chat message:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/chats/<chat-id>/messages/<message-id>/hostedContents'
```

Download hosted content:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/chats/<chat-id>/messages/<message-id>/hostedContents/<hosted-content-id>/$value' `
  -FilePath 'tmp/<file-name>'
```

Typical delegated permissions are `Chat.ReadBasic` to enumerate chat metadata and `ChatMessage.Read` to read messages and hosted content.

## Teams channel messages

Find only teams the user has joined or can access, then select a channel:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/me/joinedTeams?$select=id,displayName'

pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/teams/<team-id>/channels?$select=id,displayName,membershipType'
```

List messages:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/teams/<team-id>/channels/<channel-id>/messages?$top=50'
```

List and download channel-message hosted content:

```powershell
pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/teams/<team-id>/channels/<channel-id>/messages/<message-id>/hostedContents'

pwsh -File ".github/skills/m365-graph/graph-read.ps1" `
  -Url '@graph/teams/<team-id>/channels/<channel-id>/messages/<message-id>/hostedContents/<hosted-content-id>/$value' `
  -FilePath 'tmp/<file-name>'
```

Channel access normally requires team/channel read permissions plus `ChannelMessage.Read.All` delegated permission. These operations remain limited to teams and channels the signed-in user can access.

## Pagination and data handling

- Preserve Graph `@odata.nextLink` values and follow them with `graph-read.ps1` when a bounded result is incomplete.
- Apply explicit date ranges, keywords, folders, chats, teams, or channels. Do not enumerate an entire mailbox or Teams history without a concrete reason.
- Do not save email or chat exports into the repository. Put temporary downloads under the session's `files\` directory and delete them when no longer needed.
- Summarize returned content instead of echoing full messages into the conversation unless the user asks for the exact text.
