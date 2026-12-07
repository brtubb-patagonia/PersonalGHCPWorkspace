# Download all attachments from a Confluence page to a local folder.
# Usage: .\download-attachments.ps1 -PageId <id> -OutDir <path>
#
# Useful when a page has had images added in the Confluence editor and those
# images need to come back into a markdown copy of the page in the repo.
param(
  [Parameter(Mandatory)][string]$PageId,
  [Parameter(Mandatory)][string]$OutDir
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
if ($tokens.refresh_token) {
  [System.Environment]::SetEnvironmentVariable('ATLASSIAN_REFRESH_TOKEN', $tokens.refresh_token, 'User')
}

$h = @{ Authorization = 'Bearer ' + $tokens.access_token }
$cloudId = $profile.confluence.cloudId
$base = "https://api.atlassian.com/ex/confluence/$cloudId/wiki"

$resp = Invoke-WebRequest "$base/api/v2/pages/$PageId`/attachments?limit=100" -Headers $h -UseBasicParsing -ErrorAction SilentlyContinue -ErrorVariable listErr
if ($listErr) { Write-Host 'ERROR: attachment list failed:' $listErr; exit 1 }
$list = $resp.Content | ConvertFrom-Json

if (-not $list.results -or $list.results.Count -eq 0) {
  Write-Host 'No attachments found on page' $PageId
  exit 0
}

if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$ok = 0
foreach ($a in $list.results) {
  # downloadLink is relative to the wiki base and already carries its own query string
  $url = $base + $a.downloadLink
  $dest = Join-Path $OutDir $a.title
  Invoke-WebRequest $url -Headers $h -UseBasicParsing -OutFile $dest -ErrorAction SilentlyContinue -ErrorVariable dlErr
  if ($dlErr) {
    Write-Host ('FAILED: {0} - {1}' -f $a.title, $dlErr)
  } else {
    $size = (Get-Item $dest).Length
    Write-Host ('Saved: {0} ({1:N0} bytes)' -f $a.title, $size)
    $ok++
  }
}
Write-Host ''
Write-Host ('Downloaded {0} of {1} attachment(s) to {2}' -f $ok, $list.results.Count, $OutDir)
