# Create a new Confluence page as a child of an existing page.
# Usage: .\create-page.ps1 -ParentId <id> -Title <title> -HtmlFile <path>
#
# The space is inherited from the parent page, so only the parent id is needed.
# Use upload-page.ps1 instead to update a page that already exists.
param(
  [Parameter(Mandatory)][string]$ParentId,
  [Parameter(Mandatory)][string]$Title,
  [Parameter(Mandatory)][string]$HtmlFile
)

if (-not (Test-Path $HtmlFile)) {
  Write-Host "ERROR: html file not found: $HtmlFile"
  exit 1
}

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

$profile = Get-PersonalToolingProfile
$clientId     = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_ID',     'User')
$clientSecret = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_CLIENT_SECRET',  'User')
$refreshToken = [System.Environment]::GetEnvironmentVariable('ATLASSIAN_REFRESH_TOKEN',  'User')
$tokenBody = @{ grant_type='refresh_token'; client_id=$clientId; client_secret=$clientSecret; refresh_token=$refreshToken } | ConvertTo-Json
$tokens = Invoke-RestMethod -Uri 'https://auth.atlassian.com/oauth/token' -Method Post -ContentType 'application/json' -Body $tokenBody -ErrorAction SilentlyContinue -ErrorVariable tokenErr
if ($tokenErr) {
  if ($tokenErr -match 'refresh_token is invalid') { Write-Host 'Refresh token expired. Re-run: powershell -File setup-oauth.ps1' }
  else { Write-Host 'ERROR: token refresh failed:' $tokenErr }
  exit 1
}
# Refresh tokens rotate on every exchange - save it or the next call fails
if ($tokens.refresh_token) {
  [System.Environment]::SetEnvironmentVariable('ATLASSIAN_REFRESH_TOKEN', $tokens.refresh_token, 'User')
}

$h = @{ Authorization = 'Bearer ' + $tokens.access_token }
$cloudId = $profile.confluence.cloudId
$base = "https://api.atlassian.com/ex/confluence/$cloudId/wiki"

# Parent lookup supplies the spaceId for the new page.
$parentResp = Invoke-WebRequest "$base/api/v2/pages/$ParentId" -Headers $h -UseBasicParsing -ErrorAction SilentlyContinue -ErrorVariable parentErr
if ($parentErr) { Write-Host 'ERROR: could not fetch parent page:' $parentErr; exit 1 }
$parent = $parentResp.Content | ConvertFrom-Json
$spaceId = $parent.spaceId
Write-Host "Parent: $($parent.title)  spaceId: $spaceId"

# Manual JSON escaping - ConvertTo-Json hangs on large HTML bodies
$html = Get-Content $HtmlFile -Raw -Encoding UTF8
$escaped = $html -replace '\\', '\\\\' -replace '"', '\"' -replace "`r`n", '\n' -replace "`n", '\n' -replace "`r", '\n'
$escapedTitle = $Title -replace '\\', '\\\\' -replace '"', '\"'
$body = '{"spaceId":"' + $spaceId + '","status":"current","title":"' + $escapedTitle + '","parentId":"' + $ParentId + '","body":{"representation":"storage","value":"' + $escaped + '"}}'

# Body must be sent as UTF-8 bytes or PowerShell encodes it as ASCII and replaces
# every non-ASCII character (em dash, arrows, emoji) with '?' on the live page.
$bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($body)
$result = Invoke-WebRequest "$base/api/v2/pages" -Method Post -Headers $h -Body $bodyBytes -ContentType 'application/json; charset=utf-8' -UseBasicParsing -ErrorAction SilentlyContinue -ErrorVariable postErr
if ($postErr) { Write-Host 'ERROR: create failed:' $postErr; exit 1 }

$created = $result.Content | ConvertFrom-Json
Write-Host 'Create successful'
Write-Host "PageId: $($created.id)"
Write-Host "URL:    $($profile.confluence.siteUrl)/spaces/$($parent.spaceId)/pages/$($created.id)"
