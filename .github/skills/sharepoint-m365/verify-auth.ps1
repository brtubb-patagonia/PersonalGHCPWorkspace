Import-Module Microsoft.Graph.Authentication

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

$profile = Get-PersonalToolingProfile
# Read-only check: never triggers an interactive sign-in prompt.
$cache = Join-Path $env:USERPROFILE '.graph'
if (-not (Test-Path $cache)) {
    Write-Host "NO TOKEN CACHE at $cache - run reconnect-auth.ps1 in a real console window." -ForegroundColor Red
    exit 1
}

Connect-MgGraph -NoWelcome -ErrorAction SilentlyContinue -WarningAction SilentlyContinue | Out-Null
$c = Get-MgContext
if ($null -eq $c -or [string]::IsNullOrEmpty($c.Account)) {
    Write-Host "NO CACHED CONTEXT - run reconnect-auth.ps1 in a real console window." -ForegroundColor Red
    exit 1
}
Write-Host "Account : $($c.Account)"
Write-Host "Scopes  : $($c.Scopes -join ', ')"
try {
    $s = Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/v1.0/sites/$($profile.sharePoint.siteAddress)"
    Write-Host "SHAREPOINT OK - site: $($s.displayName)" -ForegroundColor Green
} catch {
    Write-Host "SHAREPOINT FAILED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
