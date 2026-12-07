# Lists environments from the registry and optionally tests connectivity.
# Usage: powershell -File ".github/skills/d365-odata/list-environments.ps1" [-TestConnection]

param(
    [switch]$TestConnection
)

. "$PSScriptRoot\lib-d365odata.ps1"

$registry = Get-Content (Get-D365RegistryPath) -Raw | ConvertFrom-Json

Write-Host "Default environment: $($registry.defaultEnvironment)`n" -ForegroundColor Cyan

$rows = foreach ($e in $registry.environments) {
    $status = ''
    if ($TestConnection) {
        try {
            $token = Get-D365Token -BaseUrl $e.url
            $null = Invoke-D365Get -Url "$($e.url)/data/LegalEntities?`$top=1" -Token $token
            $status = 'OK'
        } catch {
            $status = 'FAIL'
        }
    }

    [pscustomobject]@{
        Name        = $e.name
        Tier        = $e.tier
        Hosting     = $e.hosting
        Write       = $e.writePolicy
        State       = $e.state
        Reachable   = $status
        Url         = $e.url
    }
}

$rows | Format-Table -AutoSize | Out-String -Width 160 | Write-Host

foreach ($e in $registry.environments) {
    Write-Host "$($e.name): " -NoNewline -ForegroundColor Yellow
    Write-Host $e.purpose
}
