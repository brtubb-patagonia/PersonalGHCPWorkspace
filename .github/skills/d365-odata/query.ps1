# Runs a read-only OData query against a D365 environment.
# Usage:
#   pwsh -File ".github/skills/d365-odata/query.ps1" -Entity ReleasedProductsV2 -Top 10
#   pwsh -File ".github/skills/d365-odata/query.ps1" -Entity ReleasedProductsV2 -Filter "ItemNumber eq 'S1000'" -Select ItemNumber,ProductType
#   pwsh -File ".github/skills/d365-odata/query.ps1" -Entity ReleasedProductsV2 -All -OutFile tmp\products.csv

param(
    [Parameter(Mandatory = $true)][string]$Entity,
    [string]$Environment,
    [string]$Filter,
    [string[]]$Select,
    [string]$OrderBy,
    [int]$Top = 100,
    [switch]$All,
    [switch]$CrossCompany,
    [string]$Company,
    [ValidateSet('Table', 'Json', 'Csv')][string]$Format = 'Table',
    [string]$OutFile,
    [switch]$Count
)

. "$PSScriptRoot\lib-d365odata.ps1"

$env = Get-D365Environment -Name $Environment
$token = Get-D365Token -BaseUrl $env.url

# Resolve to the entity set name, since that is what the /data/ endpoint expects.
$resolved = Resolve-D365Entity -BaseUrl $env.url -Token $token -Entity $Entity
$entitySet = if ($resolved) { $resolved.EntitySetName } else { $Entity }

if (-not $resolved) {
    Write-Warning "'$Entity' did not resolve via metadata; querying it as-is. Run entity-info.ps1 if this fails."
}

$query = @()
if ($Filter)  { $query += "`$filter=$([uri]::EscapeDataString($Filter))" }
if ($Select)  { $query += "`$select=$($Select -join ',')" }
if ($OrderBy) { $query += "`$orderby=$([uri]::EscapeDataString($OrderBy))" }
if (-not $All) { $query += "`$top=$Top" }
if ($Count)   { $query += "`$count=true" }
if ($CrossCompany) { $query += "cross-company=true" }
if ($Company) { $query += "cross-company=true" }

$url = "$($env.url)/data/$entitySet" + $(if ($query.Count) { "?" + ($query -join '&') } else { '' })

Write-Host "GET $url" -ForegroundColor DarkGray
$stopwatch = [Diagnostics.Stopwatch]::StartNew()

$rows = @()
$next = $url
do {
    $response = Invoke-D365Get -Url $next -Token $token
    $rows += @($response.value)
    # @odata.nextLink drives server-side paging; only follow it when -All is set.
    $next = if ($All -and $response.PSObject.Properties.Name -contains '@odata.nextLink') {
        $response.'@odata.nextLink'
    } else { $null }
    if ($next) { Write-Host "  fetched $($rows.Count) rows, paging..." -ForegroundColor DarkGray }
} while ($next)

$stopwatch.Stop()

# Company filtering is applied client-side so it works uniformly across entities.
if ($Company) {
    $rows = $rows | Where-Object { $_.dataAreaId -eq $Company }
}

Write-Host "$($rows.Count) rows in $($stopwatch.ElapsedMilliseconds) ms`n" -ForegroundColor Green

if ($rows.Count -eq 0) { return }

# Drop OData annotations so output stays readable.
$clean = $rows | Select-Object -Property * -ExcludeProperty '@odata.etag'

if ($OutFile) {
    switch ($Format) {
        'Json' { $clean | ConvertTo-Json -Depth 5 | Set-Content $OutFile -Encoding UTF8 }
        default { $clean | Export-Csv $OutFile -NoTypeInformation -Encoding UTF8 }
    }
    Write-Host "Written to $OutFile" -ForegroundColor Green
    return
}

switch ($Format) {
    'Json' { $clean | ConvertTo-Json -Depth 5 }
    'Csv'  { $clean | ConvertTo-Csv -NoTypeInformation }
    default {
        if ($Select) {
            $clean | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
        } else {
            # Unfiltered D365 entities have too many columns for a table; list the first row instead.
            Write-Host "No -Select given; showing first row as a list. Use -Select for tabular output.`n" -ForegroundColor Yellow
            $clean | Select-Object -First 1 | Format-List | Out-String | Write-Host
        }
    }
}
