[CmdletBinding()]
param()

$az = Get-Command az -ErrorAction SilentlyContinue
if ($null -eq $az) {
    throw 'Azure CLI is not installed.'
}

$token = & az account get-access-token --resource-type ms-graph --query accessToken --output tsv 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token)) {
    Write-Error 'Azure CLI needs a delegated Microsoft Graph sign-in. Run reconnect-auth.ps1 in a real console window.'
    exit 1
}

$profile = Invoke-RestMethod `
    -Uri 'https://graph.microsoft.com/v1.0/me?$select=id,displayName,userPrincipalName' `
    -Headers @{ Authorization = "Bearer $token" } `
    -Method Get
if (-not $profile.id) {
    throw 'Microsoft Graph returned an identity response without an id.'
}

$profile | Select-Object id, displayName, userPrincipalName | ConvertTo-Json
