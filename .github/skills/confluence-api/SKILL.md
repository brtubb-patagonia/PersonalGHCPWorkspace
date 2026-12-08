---
name: confluence-api
description: Access Confluence Cloud via the REST API for reading and updating pages using the active non-secret tooling profile.
---

# Confluence API

Use the Confluence REST API v2 through PowerShell scripts in
`.github/skills/confluence-api/`. Auth is OAuth 2.0 with a rotating refresh
token.

## Auth & Config

Three Windows user environment variables are required:

```
ATLASSIAN_CLIENT_ID=<OAuth app client ID>
ATLASSIAN_CLIENT_SECRET=<OAuth app client secret>
ATLASSIAN_REFRESH_TOKEN=<long-lived refresh token>
```

Run `.github/skills/confluence-api/setup-oauth.ps1` once to obtain and save the refresh token via browser consent.

These must be set before Claude Code starts — env vars set during a session are not inherited. If API calls return 401, ask the user to verify the variables are set and restart.

## Profile Configuration

| Setting | Value |
|---------|-------|
| Config | `config/tooling.json` |
| Default profile | `patagonia` |
| Cloud, site, and space defaults | `profiles.patagonia.confluence` |
| Personal space | `~598473881` (`personalSpaceUrl`) |

The scripts read `cloudId`, `siteUrl`, and `defaultSpaceKey` from the active
profile. In the default profile, Confluence links point to the user's personal
space. For a project page in another space, pass or configure that project
space explicitly. Select a different profile with `PERSONAL_TOOLING_PROFILE`.

## Available Scripts

| Script | Purpose | Usage |
|---|---|---|
| `setup-oauth.ps1` | One-time OAuth setup - opens browser consent and saves refresh token to Windows user env vars | `powershell -File ".github/skills/confluence-api/setup-oauth.ps1"` |
| `read-page.ps1` | Fetch a single page in raw storage format (for inspection/debugging) | `powershell -File ".github/skills/confluence-api/read-page.ps1" -PageId {id}` |
| `confluence-fetch-page.ps1` | Fetch a single page and save as a markdown file. Preserves headings, code blocks, tables, nested lists, panels and image filenames, and prints a fidelity report. Add `-SaveStorage` to also write the raw storage XML sidecar. | `powershell -File ".github/skills/confluence-api/confluence-fetch-page.ps1" -PageId {id} -OutFile {path} [-SaveStorage]` |
| `markdown-to-storage.ps1` | Convert a markdown file to Confluence storage-format XHTML, ready for `upload-page.ps1`. Refuses to write malformed output. Handles fenced code blocks (with language), images, tables, nested lists and wrapped list-item continuations. Macros it cannot express (panels, expand, status) still become plain markup - check the fidelity report from the fetch before a full-body replacement. | `powershell -File ".github/skills/confluence-api/markdown-to-storage.ps1" -MarkdownFile {path} -OutFile "tmp/confluence-update.html" -StartMarker '^##\s+Overview\s*$' -IncludeToc` |
| `upload-page.ps1` | Upload updated page content (read from an HTML file) back to Confluence | `powershell -File ".github/skills/confluence-api/upload-page.ps1" -PageId {id} -Title "{title}" -HtmlFile "tmp/confluence-update.html"` |
| `create-page.ps1` | Create a **new** page as a child of an existing one. Space is inherited from the parent, so only the parent id is needed. Prints the new page id and URL. Use `upload-page.ps1` instead when the page already exists. | `powershell -File ".github/skills/confluence-api/create-page.ps1" -ParentId {id} -Title "{title}" -HtmlFile "tmp/confluence-update.html"` |
| `lib-converters.ps1` | Shared library - defines `Convert-StorageToMarkdown` (fetch direction) and `Convert-MarkdownToStorage` (upload direction). Dot-source in other scripts; do not call directly. | `. (Join-Path $PSScriptRoot 'lib-converters.ps1')` |
| `test-converters.ps1` | Regression tests for both converters. No network needed. **Run after any change to `lib-converters.ps1`.** | `powershell -File ".github/skills/confluence-api/test-converters.ps1"` |
| `download-attachments.ps1` | Download all attachments (images etc.) from a page to a local folder. **Requires the `read:attachment:confluence` scope, which the current OAuth app does not have** - see Known Quirks. | `powershell -File ".github/skills/confluence-api/download-attachments.ps1" -PageId {id} -OutDir "docs/images/{page}"` |

Prefer reusing these scripts over generating new ad hoc ones. For fetching one-off pages, use `confluence-fetch-page.ps1`.

## Core Operations

### Get Page (storage format)

Use the `read-page.ps1` script. Returns title, version number, and full body in Confluence storage format (XHTML).

```
powershell -File ".github/skills/confluence-api/read-page.ps1" -PageId {pageId}
```

### Create Page

To add a **new** child page, convert the markdown as for an update, then call `create-page.ps1` with the parent id. The space is read from the parent, and the script prints the new page id and URL:

```
powershell -File ".github/skills/confluence-api/create-page.ps1" -ParentId {parentPageId} -Title "{page title}" -HtmlFile "tmp/confluence-update.html"
```

Creation uses `POST /api/v2/pages` and takes no version number - versioning only applies to updates. Verify afterwards by re-fetching with `confluence-fetch-page.ps1` and checking the heading and table counts against the source.

### Update Page

Confluence requires the **complete page body** on every update — partial updates are not supported. The `upload-page.ps1` script handles fetching the current version automatically.

**Step 1** — Build the full updated body and write it to `tmp/confluence-update.html`.

If the source is markdown (e.g. a spec in `specs/` that was originally fetched with `confluence-fetch-page.ps1`), convert it rather than hand-authoring the storage XHTML:

```
powershell -File ".github/skills/confluence-api/markdown-to-storage.ps1" -MarkdownFile "specs/my-spec.md" -OutFile "tmp/confluence-update.html" -StartMarker '^##\s+Overview\s*$' -IncludeToc
```

- `-StartMarker` skips everything before the first matching line. Files produced by `confluence-fetch-page.ps1` begin with a title + `> **Source:**` link preamble that is a **fetch artefact, not page content** — point the marker at the first real heading so it is not re-uploaded into the body.
- `-IncludeToc` prepends the table of contents macro. Include it if the live page starts with one, or it will be lost on upload.

Otherwise write the storage XHTML directly with the Write tool.

**Step 2** — Run the upload script:

```
powershell -File ".github/skills/confluence-api/upload-page.ps1" -PageId {pageId} -Title "{page title}" -HtmlFile "tmp/confluence-update.html"
```

**Before overwriting an established page**, confirm a full-body replacement is safe — there is no partial update, so anything not in the new body is lost:

1. Fetch the live page to a scratch file with `confluence-fetch-page.ps1 -SaveStorage` and compare headings against your source. Content present live but missing locally will be **destroyed**. The fetch prints a `Headings: n live / n converted` line — if those numbers match, a heading present live but missing from your source is **real drift**, not conversion loss.
2. Read the fetch's "Not representable in markdown" report. A page listing only `internal link` entries is safe to round-trip. One listing panels, expand macros or status lozenges will have those flattened to plain markup — use the targeted storage edit below instead.
3. After uploading, re-fetch and diff the headings to confirm the result.

### Targeted Edit (preferred when the page has macros)

For a small change to a macro-rich page, **do not round-trip through markdown** — patch the storage XHTML directly. This preserves every macro, panel, code block, `local-id` and `ac:macro-id` byte for byte, because nothing is re-rendered.

**Step 1** — Capture the body: run `read-page.ps1` and keep everything after the `--- BODY ---` marker.

**Step 2** — For each change, assert the target string matches **exactly once** before replacing, and abort the whole patch if any target matches 0 or 2+ times. Silent partial application is the main risk here:

```powershell
$count = ([regex]::Matches($out, [regex]::Escape($old))).Count
if ($count -ne 1) { Write-Host "FAIL - expected 1 match, found $count"; $fail = $true }
else { $out = $out.Replace($old, $new) }
```

**Step 3** — Check invariants against the original before uploading: counts of `ac:name="code"`, `"note"`, `"info"`, `"toc"`, `<![CDATA[`, `<h1-3` and `local-id="` must all be unchanged. Then confirm well-formedness (the `ac:`/`ri:` prefixes need binding):

```powershell
$wrapped = '<root xmlns:ac="http://x" xmlns:ri="http://y" xmlns:at="http://z">' + $out + '</root>'
$null = Select-Xml -Content $wrapped -XPath '//*' -ErrorAction SilentlyContinue -ErrorVariable xmlErr
```

**Step 4** — Write to `tmp/confluence-update.html` and upload with `upload-page.ps1`, then re-fetch and re-check the same counts.

Inside a `<![CDATA[...]]>` block (code macro content) write plain text with no HTML escaping. Outside it, escape `<`, `>` and `&` normally — e.g. `TO_TIMESTAMP_NTZ(?)` preceded by a comparison operator becomes `&gt; TO_TIMESTAMP_NTZ(?)`.

### CQL Search

Write a temporary .ps1 file for CQL searches (do not use `powershell -Command` — bash eats `$` variables). Example script:

```powershell
. ".\scripts\lib-config.ps1"
$clientId     = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_ID',     'User')
$clientSecret = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_SECRET',  'User')
$refreshToken = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_REFRESH_TOKEN',  'User')
$tokenBody = @{ grant_type='refresh_token'; client_id=$clientId; client_secret=$clientSecret; refresh_token=$refreshToken } | ConvertTo-Json
$tokens = Invoke-RestMethod -Uri 'https://auth.atlassian.com/oauth/token' -Method Post -ContentType 'application/json' -Body $tokenBody -ErrorAction SilentlyContinue -ErrorVariable tokenErr
if ($tokenErr) { Write-Host 'ERROR: token:' $tokenErr; exit 1 }
$h = @{ Authorization = 'Bearer ' + $tokens.access_token }
$profile = Get-PersonalToolingProfile
$cloudId = $profile.confluence.cloudId
$cql = [uri]::EscapeDataString('space = "<space-key>" AND type = page ORDER BY title ASC')
$r = Invoke-RestMethod "https://api.atlassian.com/ex/confluence/$cloudId/wiki/rest/api/content/search?cql=$cql&limit=50" -Headers $h -ErrorAction SilentlyContinue -ErrorVariable searchErr
if ($searchErr) { Write-Host 'ERROR:' $searchErr; exit 1 }
$r.results | Select-Object id, title | ConvertTo-Json
```

Save to a temp file (e.g. `confluence-search.ps1`) and run with `powershell -File`.

## Known Quirks

- **OAuth required** — Patagonia SSO blocks API token basic auth; OAuth 2.0 refresh token flow is the only viable auth path.
- **Always use script files** — never use `powershell -Command "..."` with multi-line scripts; bash eats `$` variable references before PowerShell sees them. Write to a `.ps1` file and call `powershell -File`.
- **Use `Invoke-WebRequest -UseBasicParsing` for page GETs** — `Invoke-RestMethod` returns 400 on v2 GET endpoints in this environment. `Invoke-WebRequest -UseBasicParsing` + `ConvertFrom-Json` works correctly.
- **Backtick before `?` in query strings is required** — use `` $PageId`?body-format=storage `` not `$PageId?body-format=storage`. Without the backtick, PowerShell misparsed `$PageId?body` as a variable expression, stripping the query string and causing a 400.
- **Refresh tokens rotate** — Atlassian issues a new refresh token on every token exchange. Scripts must save `$tokens.refresh_token` back to the `ATLASSIAN_REFRESH_TOKEN` user env var after each successful token call, or the next call will fail with `refresh_token is invalid`.
- **Manual JSON escaping for upload body** — `ConvertTo-Json -Depth 10` on large HTML bodies causes hangs. The `upload-page.ps1` script uses manual string escaping instead.
- **API v2 requires granular scopes** — classic scopes (`read:confluence-content.all`) do not work with `/wiki/api/v2/`. Use granular scopes: `read:page:confluence`, `write:page:confluence`, `read:space:confluence`, `search:confluence`.
- **Attachments cannot be downloaded with the current scopes** — the OAuth app grants only `read:page`, `write:page`, `read:space`, `search` (plus `offline_access`, `read:me`). Both `/api/v2/pages/{id}/attachments` and the v1 `/rest/api/content/{id}/child/attachment` return `401 Unauthorized; scope does not match`. To enable `download-attachments.ps1`, add **`read:attachment:confluence`** to the OAuth app in the Atlassian developer console, then re-run `setup-oauth.ps1` to re-consent. Until then the fetch emits attachment *references* (filenames) but the bytes cannot be pulled down — the links resolve only if someone downloads the files beside the markdown later.
- **Attached files are references, not content** — a file card in the editor is an `<ac:structured-macro ac:name="view-file">` whose filename is an `<ri:attachment>` nested inside an `<ac:parameter>`, so the macro's own `InnerText` is empty. Anything reading the parameter as text sees nothing and drops the file silently. `Convert-StorageToMarkdown` digs the filename out of the child element and emits `[name.pdf](<name.pdf>)`, one per line. Filenames routinely contain spaces and brackets (`[EXTERNAL] Patagonia ... .pdf`), so the target is angle-bracket wrapped and `[`/`]` in the link text are escaped. `viewpdf`, `viewdoc`, `viewxls`, `viewppt` and `multimedia` are handled the same way.
- **Images round-trip by filename** — `Convert-StorageToMarkdown` renders `<ac:image>` as `![alt](filename.png)` and `Convert-MarkdownToStorage` turns that back into `<ac:image><ri:attachment ri:filename="..."/></ac:image>`. The image itself is an *attachment* on the page, so this only works when re-uploading to the **same page** the file was fetched from. Moving that markdown to a different page produces broken image references, because the attachment does not exist there.
- **Link targets survive only when storage has one** — `<ac:link>` to an attachment or an `<ri:url>` keeps a real markdown target. A link to another Confluence *page* records only `ri:content-title`, with no page id or URL, so it degrades to plain text. That is why `PBI 222127 - ... - Tech Spec` appears as bare text in fetched specs rather than a link.
- **Images round-trip by filename** — `Convert-StorageToMarkdown` renders `<ac:image>` as `![alt](filename.png)` and `Convert-MarkdownToStorage` turns that back into `<ac:image><ri:attachment ri:filename="..."/></ac:image>`. The image itself is an *attachment* on the page, so this only works when re-uploading to the **same page** the file was fetched from. Moving that markdown to a different page produces broken image references, because the attachment does not exist there.
- **CQL search uses v1 endpoint** — use `/wiki/rest/api/content/search` for CQL; the v2 search endpoint uses a different query format.
- **Storage format is XHTML** — page bodies use Confluence's structured markup, not markdown. Uploaded content must be in storage format HTML.
- **Storage format is XML but carries HTML entities** — bodies contain `&nbsp;`, `&rsquo;`, `&mdash;` and friends, which are undefined in XML and make a raw `LoadXml` fail. `Convert-StorageToMarkdown` decodes every named entity except the five XML built-ins before parsing, and parks `<![CDATA[...]]>` sections first so code containing a literal `&nbsp;` is not rewritten. The `ac:`, `ri:` and `at:` prefixes also have to be bound by a wrapper element or the parse fails on the first macro.
- **Never convert storage format with regex** — storage format is XML and `Convert-StorageToMarkdown` parses it as XML. It used to be a chain of regexes, and that chain silently destroyed most of every macro-rich page. The trap: a self-closing macro such as `<ac:structured-macro ac:name="toc" ... />` matches the opening half of `<ac:structured-macro[^>]*>.*?</ac:structured-macro>`, so the lazy tail ran on to the **next** macro's closing tag and deleted every heading, paragraph and code block in between. A single TOC macro at the top of a page was enough to swallow the page. The same flaw truncated on nested macros. On page `4551606273` the old converter emitted 25.6 KB of markdown from a 105.9 KB body, losing 7 headings and all 4 code blocks; the parser-based version returns 70.1 KB with 17/17 headings and 4/4 code blocks. If you ever need to touch this conversion, run `test-converters.ps1` — it pins all of these cases.
- **What a markdown round trip still cannot carry** — panels (`info`/`note`/`warning`/`tip`) become blockquotes, `expand` becomes a bold heading plus its body, `status` lozenges become inline code, and Confluence *internal* links become plain text (storage format records a page title, not a resolvable URL). None of this is content loss on fetch — the text survives — but re-uploading replaces the macro with the plain equivalent. `confluence-fetch-page.ps1` prints exactly which of these a page contains; if the list is empty, the page round-trips cleanly.
- **Fetch prints a fidelity report** — `confluence-fetch-page.ps1` compares heading, code-block, image and attached-file counts in the live storage against the converted markdown and warns when they disagree. Treat any warning as "do not re-upload this file". Use `-SaveStorage` to keep the raw storage XML alongside the markdown for targeted edits.
- **Malformed bodies fall back, loudly** — if a page body does not parse as XML, the converter prints a `WARNING: storage body did not parse as XML` line and uses a degraded regex path. Output from that path is lower fidelity and must not be re-uploaded.
- **Confluence reorders `<ac:parameter>` on save** — after uploading a code macro, the server normalizes child order (e.g. `language` moves after `breakoutMode`/`breakoutWidth`), so a re-fetched body will differ from what you sent by a few characters. This is benign. When verifying an upload, compare element/macro *counts* rather than expecting a byte-identical round trip.
- **Angle brackets inside inline code** — text like `` `WHERE Id = <value>` `` must be escaped to `&lt;value&gt;` or Confluence eats it as a tag. `Convert-MarkdownToStorage` extracts code spans before any other processing and reinserts them escaped, which handles this; hand-authored HTML must do it manually.
- **`-ErrorAction` does not work on .NET method calls** — it is a cmdlet parameter. `$xml.LoadXml(...)` throws a terminating error that `-ErrorAction SilentlyContinue` cannot suppress, and try/catch is banned here. Use a cmdlet that supports it instead, e.g. `Select-Xml -Content $s -XPath '//*' -ErrorAction SilentlyContinue -ErrorVariable err`.
- **Version number is mandatory** on updates — omitting it or using the wrong version causes a 409 conflict error. The `upload-page.ps1` script fetches the current version automatically.
- **Complete body required** — there is no partial-update API; re-supply all existing sections unchanged.
- **`tmp/confluence-update.html`** is pre-allowed in `.claude/settings.json`; use it as the staging file for all uploads.
- **`.ps1` files must use ASCII-safe characters** — PowerShell reads scripts as Windows-1252 by default; non-ASCII characters (em dash, smart quotes, etc.) cause parse errors. Use `-` instead of `--`, straight quotes only.
- **Never use `try/catch` in PowerShell 5.1 scripts** — use `-ErrorAction SilentlyContinue -ErrorVariable errVar` and check `if ($errVar) { ... exit 1 }`.
- **Read Windows user env vars with `[System.Environment]::GetEnvironmentVariable('VAR', 'User')`** — `$env:VAR` only reads process-level env vars and will be empty if set outside the current session.
