[CmdletBinding()]
param()

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

$profile = Get-PersonalToolingProfile
$az = Get-Command az -ErrorAction SilentlyContinue
if ($null -eq $az) {
    throw 'Azure CLI is not installed.'
}

Write-Host "Sign in with your $($profile.m365.tenant) account in the browser." -ForegroundColor Cyan
Write-Host 'Requesting the Microsoft Graph permissions already preauthorized for Azure CLI.' -ForegroundColor Cyan
Write-Host 'No secret or password is stored in this repository.' -ForegroundColor Cyan
Write-Host 'If Patagonia requires admin approval, submit the approval request shown by Microsoft Entra.' -ForegroundColor Yellow

& az login --tenant $profile.m365.tenant --allow-no-subscriptions --scope 'https://graph.microsoft.com/.default'
if ($LASTEXITCODE -ne 0) {
    Read-Host "`nSign-in failed. Press Enter to close"
    exit 1
}

& az account get-access-token --resource-type ms-graph --query "{tenant:tenant,account:az_user}" --output json
if ($LASTEXITCODE -ne 0) {
    Read-Host "`nGraph token could not be read. Press Enter to close"
    exit 1
}

Read-Host "`nSign-in complete. Press Enter to close"
