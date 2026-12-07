param(
    [Parameter(Mandatory)][string]$PageId,
    [Parameter(Mandatory)][string]$OutFile,
    [switch]$SaveStorage
)

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

$profile = Get-PersonalToolingProfile
$clientId     = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_ID',     'User')
$clientSecret = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_SECRET',  'User')
$refreshToken = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_REFRESH_TOKEN',  'User')
$tokenBody = @{ grant_type='refresh_token'; client_id=$clientId; client_secret=$clientSecret; refresh_token=$refreshToken } | ConvertTo-Json
$tokens = Invoke-RestMethod -Uri 'https://auth.atlassian.com/oauth/token' -Method Post -ContentType 'application/json' -Body $tokenBody -ErrorAction SilentlyContinue -ErrorVariable tokenErr
if ($tokenErr) { Write-Host 'ERROR: token:' $tokenErr; exit 1 }
# Save rotated refresh token so next call succeeds
if ($tokens.refresh_token) {
  [System.Environment]::SetEnvironmentVariable('ATLASSIAN_REFRESH_TOKEN', $tokens.refresh_token, 'User')
}

$h = @{ Authorization = 'Bearer ' + $tokens.access_token }
$cloudId = $profile.confluence.cloudId

. (Join-Path $PSScriptRoot 'lib-converters.ps1')

$resp = Invoke-WebRequest "https://api.atlassian.com/ex/confluence/$cloudId/wiki/api/v2/pages/$PageId`?body-format=storage" -Headers $h -UseBasicParsing -ErrorAction SilentlyContinue -ErrorVariable pageErr
if ($pageErr) { Write-Host 'ERROR fetching page:' $pageErr; exit 1 }
# Decode the raw bytes as UTF-8 explicitly. $resp.Content picks an encoding from
# the Content-Type charset and falls back to Latin-1, which turns every emoji,
# arrow and accented character into mojibake.
$page = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray()) | ConvertFrom-Json
$title = $page.title
$body  = $page.body.storage.value

$md = Convert-StorageToMarkdown $body
$pageUrl = "$($profile.confluence.siteUrl)/spaces/$($profile.confluence.defaultSpaceKey)/pages/$PageId"
$header = "# $title`n`n> **Source:** [$title]($pageUrl) - Confluence`n`n---`n`n"
$full = $header + $md
[System.IO.File]::WriteAllText($OutFile, $full, [System.Text.Encoding]::UTF8)
Write-Host "Saved: $OutFile"

if ($SaveStorage) {
    $storageFile = [System.IO.Path]::ChangeExtension($OutFile, '.storage.xml')
    [System.IO.File]::WriteAllText($storageFile, $body, [System.Text.Encoding]::UTF8)
    Write-Host "Saved raw storage: $storageFile"
}

# Fidelity check - the source of truth is the storage body, so anything the
# markdown cannot represent is reported rather than left for someone to
# discover after a re-upload has already destroyed it.
$srcHeadings = ([regex]::Matches($body, '<h[1-6][ >]')).Count
$mdHeadings  = ([regex]::Matches($md, '(?m)^#{1,6}\s')).Count
$srcCode     = ([regex]::Matches($body, 'ac:name="(?:code|noformat)"')).Count
$mdCode      = ([regex]::Matches($md, '(?m)^```')).Count / 2
$srcTables   = ([regex]::Matches($body, '<table')).Count
$srcImages   = ([regex]::Matches($body, '<ac:image')).Count
$srcFiles    = ([regex]::Matches($body, 'ac:name="(?:view-file|viewpdf|viewdoc|viewxls|viewppt|multimedia)"')).Count
$mdImages    = ([regex]::Matches($md, '!\[')).Count
$mdRefs      = ([regex]::Matches($md, '(?<!!)\[[^\]]*\]\(')).Count

Write-Host ''
Write-Host ("Headings: {0} live / {1} converted" -f $srcHeadings, $mdHeadings)
Write-Host ("Code blocks: {0} live / {1} converted" -f $srcCode, $mdCode)
Write-Host ("Images: {0} live / {1} converted" -f $srcImages, $mdImages)
Write-Host ("Attached files: {0} live  Tables: {1}  Links: {2}" -f $srcFiles, $srcTables, $mdRefs)

$problems = @()
if ($mdHeadings -lt $srcHeadings) { $problems += "$($srcHeadings - $mdHeadings) heading(s) did not convert" }
if ($mdCode -lt $srcCode) { $problems += "$($srcCode - $mdCode) code block(s) did not convert" }
if ($mdImages -lt $srcImages) { $problems += "$($srcImages - $mdImages) image(s) did not convert" }
if ($srcFiles -gt 0 -and $mdRefs -lt $srcFiles) { $problems += "$($srcFiles - $mdRefs) attached file reference(s) did not convert" }
if ($problems.Count -gt 0) {
    Write-Host ''
    Write-Host 'WARNING - content did not survive conversion:'
    $problems | ForEach-Object { Write-Host "  $_" }
    Write-Host '  Do NOT re-upload this file. Use read-page.ps1 and a targeted storage edit.'
}

$loss = Get-CnvLossReport
if ($loss.Count -gt 0) {
    Write-Host ''
    Write-Host 'Not representable in markdown - re-uploading this file would replace these with plain text:'
    $loss | ForEach-Object { Write-Host "  $_" }
}
