# Read a Confluence page in storage format.
# Usage: .\read-page.ps1 -PageId <id>
param([Parameter(Mandatory)][string]$PageId)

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

# Use Invoke-WebRequest -UseBasicParsing - Invoke-RestMethod returns 400 on v2 GET in this environment.
# Backtick before ? is required - without it PowerShell misparsed $PageId?body as a variable expression, causing 400.
$resp = Invoke-WebRequest "https://api.atlassian.com/ex/confluence/$cloudId/wiki/api/v2/pages/$PageId`?body-format=storage" -Headers $h -UseBasicParsing -ErrorAction SilentlyContinue -ErrorVariable pageErr
if ($pageErr) { Write-Host 'ERROR:' $pageErr; exit 1 }
# Decode raw bytes as UTF-8 - $resp.Content falls back to Latin-1 and mangles
# every non-ASCII character.
$page = [System.Text.Encoding]::UTF8.GetString($resp.RawContentStream.ToArray()) | ConvertFrom-Json
Write-Host 'Title:' $page.title
Write-Host 'Version:' $page.version.number
Write-Host '--- BODY ---'
$page.body.storage.value
