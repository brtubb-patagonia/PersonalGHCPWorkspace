# Upload a Confluence page from a local HTML file.
# Usage: .\upload-page.ps1 -PageId <id> -Title <title> -HtmlFile <path>
param(
  [Parameter(Mandatory)][string]$PageId,
  [Parameter(Mandatory)][string]$Title,
  [Parameter(Mandatory)][string]$HtmlFile
)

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
# Save rotated refresh token so next call succeeds
if ($tokens.refresh_token) {
  [System.Environment]::SetEnvironmentVariable('ATLASSIAN_REFRESH_TOKEN', $tokens.refresh_token, 'User')
}

$h = @{ Authorization = 'Bearer ' + $tokens.access_token }
$cloudId = $profile.confluence.cloudId
$base = "https://api.atlassian.com/ex/confluence/$cloudId/wiki"

# Use Invoke-WebRequest -UseBasicParsing for GET - Invoke-RestMethod returns 400 on v2 in this environment
$pageResp = Invoke-WebRequest "$base/api/v2/pages/$PageId" -Headers $h -UseBasicParsing -ErrorAction SilentlyContinue -ErrorVariable pageErr
if ($pageErr) { Write-Host 'ERROR: could not fetch page:' $pageErr; exit 1 }
$page = $pageResp.Content | ConvertFrom-Json
$nextVersion = $page.version.number + 1
Write-Host "Current version: $($page.version.number) -> uploading as version $nextVersion"

# Build JSON body with manual escaping - avoids ConvertTo-Json encoding issues with large HTML
$html = Get-Content $HtmlFile -Raw -Encoding UTF8
$escaped = $html -replace '\\', '\\\\' -replace '"', '\"' -replace "`r`n", '\n' -replace "`n", '\n' -replace "`r", '\n'
$escapedTitle = $Title -replace '\\', '\\\\' -replace '"', '\"'
$body = '{"id":"' + $PageId + '","status":"current","title":"' + $escapedTitle + '","version":{"number":' + $nextVersion + '},"body":{"representation":"storage","value":"' + $escaped + '"}}'

$uploadHeaders = @{ Authorization = 'Bearer ' + $tokens.access_token }
# Body must be sent as UTF-8 bytes. Passing the string directly makes PowerShell
# encode it as ASCII, which silently replaces every non-ASCII character (emoji,
# arrows, accents) with '?' on the live page.
$bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($body)
$result = Invoke-WebRequest "$base/api/v2/pages/$PageId" -Method Put -Headers $uploadHeaders -Body $bodyBytes -ContentType 'application/json; charset=utf-8' -UseBasicParsing -ErrorAction SilentlyContinue -ErrorVariable putErr
if ($putErr) { Write-Host 'ERROR: update failed:' $putErr; exit 1 }
Write-Host 'Update successful'
