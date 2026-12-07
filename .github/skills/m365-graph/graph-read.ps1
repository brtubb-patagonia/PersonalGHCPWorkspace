[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Url,

    [string] $FilePath,

    [string] $ConsistencyLevel
)

$ErrorActionPreference = 'Stop'

$az = Get-Command az -ErrorAction SilentlyContinue
if ($null -eq $az) {
    throw 'Azure CLI is not installed.'
}

if ($Url.StartsWith('@graphbeta', [System.StringComparison]::OrdinalIgnoreCase)) {
    $resolvedUrl = 'https://graph.microsoft.com/beta' + $Url.Substring('@graphbeta'.Length)
}
elseif ($Url.StartsWith('@graph', [System.StringComparison]::OrdinalIgnoreCase)) {
    $resolvedUrl = 'https://graph.microsoft.com/v1.0' + $Url.Substring('@graph'.Length)
}
else {
    $resolvedUrl = $Url
}

[Uri]$uri = $null
if (-not [Uri]::TryCreate($resolvedUrl, [UriKind]::Absolute, [ref]$uri) -or
    $uri.Scheme -ne 'https' -or
    $uri.Host -ne 'graph.microsoft.com' -or
    ($uri.AbsolutePath -notmatch '^/(v1\.0|beta)(/|$)')) {
    throw 'Url must be an HTTPS Microsoft Graph v1.0 or beta endpoint.'
}

$token = & az account get-access-token --resource-type ms-graph --query accessToken --output tsv 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token)) {
    throw 'Azure CLI needs a delegated Microsoft Graph sign-in. Run reconnect-auth.ps1 first.'
}

$headers = @{ Authorization = "Bearer $token" }
if ($ConsistencyLevel) {
    $headers.ConsistencyLevel = $ConsistencyLevel
}

if ($FilePath) {
    $destination = [System.IO.Path]::GetFullPath($FilePath)
    $parent = Split-Path -Parent $destination
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Invoke-WebRequest -Uri $resolvedUrl -Headers $headers -Method Get -OutFile $destination -ErrorAction Stop
}
else {
    Invoke-RestMethod -Uri $resolvedUrl -Headers $headers -Method Get -ErrorAction Stop | ConvertTo-Json -Depth 100
}

exit 0
