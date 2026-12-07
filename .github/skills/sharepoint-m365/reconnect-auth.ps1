$scopes = @('Sites.FullControl.All','Files.Read.All','User.Read')

Import-Module Microsoft.Graph.Authentication

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

$profile = Get-PersonalToolingProfile
$cache  = Join-Path $env:USERPROFILE '.graph'
$backup = "$cache.bak"
if (Test-Path $cache) {
    Copy-Item $cache $backup -Recurse -Force
    Write-Host "Backed up existing token cache to $backup" -ForegroundColor Green
}

Write-Host "Requesting: $($scopes -join ', ')" -ForegroundColor Cyan
Write-Host "A browser window will open - it may be HIDDEN BEHIND other windows.`n" -ForegroundColor Yellow

try {
    Connect-MgGraph -Scopes $scopes -ContextScope CurrentUser -NoWelcome
    $ctx = Get-MgContext
    if ($null -eq $ctx -or [string]::IsNullOrEmpty($ctx.Account)) {
        throw "Connect returned an empty context - consent was not granted."
    }
    Write-Host "Account : $($ctx.Account)"
    Write-Host "Scopes  : $($ctx.Scopes -join ', ')"
} catch {
    Write-Host "CONNECT FAILED: $($_.Exception.Message)" -ForegroundColor Red
    if (Test-Path $backup) {
        Copy-Item $backup $cache -Recurse -Force
        Write-Host "Restored previous token cache from backup." -ForegroundColor Yellow
    }
    Read-Host "`nPress Enter to close"
    exit 1
}

try {
    $s = Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/v1.0/sites/$($profile.sharePoint.siteAddress)"
    Write-Host "SHAREPOINT OK - site: $($s.displayName)" -ForegroundColor Green
} catch {
    Write-Host "SHAREPOINT FAILED: $($_.Exception.Message)" -ForegroundColor Red
}

Read-Host "`nDone. Press Enter to close"
