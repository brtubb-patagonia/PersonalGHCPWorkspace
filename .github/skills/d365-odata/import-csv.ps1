# Imports a CSV into a D365 data entity using OData $batch.
#
# Usage:
#   # Preview only - no writes, validates columns and types against metadata
#   pwsh -File ".github/skills/d365-odata/import-csv.ps1" -Entity <EntityName> -Path tmp\import.csv -DryRun
#
#   # Real load (writePolicy=ask environments require -ConfirmWrite)
#   pwsh -File ".github/skills/d365-odata/import-csv.ps1" -Entity <EntityName> -Path tmp\import.csv -Environment uat -ConfirmWrite
#
#   # Upsert on the entity key instead of insert
#   pwsh -File ".github/skills/d365-odata/import-csv.ps1" -Entity <EntityName> -Path tmp\import.csv -Mode Upsert -ConfirmWrite

param(
    [Parameter(Mandatory = $true)][string]$Entity,
    [Parameter(Mandatory = $true)][string]$Path,
    [string]$Environment,
    [ValidateSet('Insert', 'Upsert')][string]$Mode = 'Insert',
    [int]$BatchSize = 100,
    [string]$Company,
    [string[]]$IgnoreColumns,
    [switch]$Atomic,
    [switch]$DryRun,
    [switch]$ConfirmWrite,
    [switch]$ContinueOnError,
    [string]$ErrorFile
)

. "$PSScriptRoot\lib-d365odata.ps1"

if ($BatchSize -lt 1 -or $BatchSize -gt 1000) {
    throw "-BatchSize must be between 1 and 1000 (D365 caps a batch at 1000 operations)."
}
if (-not (Test-Path $Path)) { throw "CSV not found: $Path" }

$env = Get-D365Environment -Name $Environment
Write-Host "Environment : $($env.name) - $($env.displayName)" -ForegroundColor Cyan
Write-Host "Write policy: $($env.writePolicy)"

if (-not $DryRun) {
    Assert-D365WriteAllowed -Environment $env -ConfirmWrite:$ConfirmWrite
}

$token = Get-D365Token -BaseUrl $env.url

$resolved = Resolve-D365Entity -BaseUrl $env.url -Token $token -Entity $Entity
if (-not $resolved) {
    throw "'$Entity' is not exposed via OData on $($env.name). Run entity-info.ps1 -Entity $Entity to see why."
}
if ($resolved.Metadata.IsReadOnly) {
    throw "Entity '$($resolved.EntityName)' is read-only and cannot accept writes."
}

$entitySet = $resolved.EntitySetName
$properties = $resolved.Metadata.Properties
$typeMap = @{}
foreach ($p in $properties) { $typeMap[$p.Name] = $p.TypeName }

$rows = @(Import-Csv -Path $Path)
if ($rows.Count -eq 0) { throw "CSV contains no data rows." }

$csvColumns = $rows[0].PSObject.Properties.Name
$skip = @($IgnoreColumns) + @('dataAreaId')

# Validate CSV headers against entity metadata before sending anything.
# @() guards keep .Count valid when only one column matches.
$unknown = @($csvColumns | Where-Object { $_ -notin $typeMap.Keys -and $_ -notin $skip })
$writable = @($csvColumns | Where-Object { $_ -in $typeMap.Keys })

Write-Host "`nCSV file    : $Path"
Write-Host "Entity      : $($resolved.EntityName) -> /data/$entitySet"
Write-Host "Rows        : $($rows.Count)"
Write-Host "Mapped cols : $($writable.Count) of $(@($csvColumns).Count)"

if ($unknown.Count -gt 0) {
    Write-Host "`nUnmapped CSV columns (will be skipped):" -ForegroundColor Yellow
    foreach ($c in $unknown) { Write-Host "  - $c" -ForegroundColor Yellow }
    Write-Host "  Use -IgnoreColumns to silence, or check the entity field names." -ForegroundColor DarkGray
}

$keyFields = @($properties | Where-Object { $_.IsKey } | ForEach-Object { $_.Name })
if ($Mode -eq 'Upsert') {
    $missingKeys = @($keyFields | Where-Object { $_ -notin $csvColumns -and $_ -ne 'dataAreaId' })
    if ($missingKeys.Count -gt 0) {
        throw "Upsert needs every key field in the CSV. Missing: $($missingKeys -join ', ')"
    }
    Write-Host "Upsert keys : $($keyFields -join ', ')"
}

# Build one operation per CSV row, coercing values to the entity's EDM types.
$operations = @()
$rowIndex = 0
$conversionErrors = @()

foreach ($row in $rows) {
    $rowIndex++
    $body = @{}
    foreach ($col in $writable) {
        try {
            $value = ConvertTo-D365Value -Value $row.$col -EdmType $typeMap[$col]
            if ($null -ne $value) { $body[$col] = $value }
        } catch {
            $conversionErrors += [pscustomobject]@{
                Row = $rowIndex; Column = $col; Value = $row.$col
                Expected = $typeMap[$col]; Message = $_.Exception.Message
            }
        }
    }
    if ($Company) { $body['dataAreaId'] = $Company }

    $url = if ($Mode -eq 'Upsert') {
        # Key predicate addresses the specific record for PATCH-based upsert.
        $predicate = ($keyFields | ForEach-Object {
            $v = if ($_ -eq 'dataAreaId' -and $Company) { $Company } else { $row.$_ }
            "$_='$v'"
        }) -join ','
        "$($env.url)/data/$entitySet($predicate)"
    } else {
        "$($env.url)/data/$entitySet"
    }

    $operations += @{
        Method = $(if ($Mode -eq 'Upsert') { 'PATCH' } else { 'POST' })
        Url    = $url
        Body   = $body
    }
}

if ($conversionErrors.Count -gt 0) {
    Write-Host "`n$($conversionErrors.Count) type conversion problems:" -ForegroundColor Red
    $conversionErrors | Select-Object -First 10 | Format-Table -AutoSize | Out-String -Width 160 | Write-Host
    if (-not $ContinueOnError) {
        throw "Fix the CSV or pass -ContinueOnError to send rows with the offending fields omitted."
    }
}

if ($DryRun) {
    Write-Host "`n--- DRY RUN - nothing was sent ---" -ForegroundColor Magenta
    Write-Host "Would send $($operations.Count) $($operations[0].Method) operations in $([math]::Ceiling($operations.Count / $BatchSize)) batch(es).`n"
    Write-Host "Sample payload (row 1):" -ForegroundColor Cyan
    Write-Host ($operations[0].Body | ConvertTo-Json -Depth 5)
    Write-Host "`nTarget: $($operations[0].Url)"
    return
}

# Send in chunks; each row is its own changeset unless -Atomic was requested.
$results = @()
$batchNumber = 0
$totalBatches = [math]::Ceiling($operations.Count / $BatchSize)
$stopwatch = [Diagnostics.Stopwatch]::StartNew()

for ($i = 0; $i -lt $operations.Count; $i += $BatchSize) {
    $batchNumber++
    $chunk = $operations[$i..([math]::Min($i + $BatchSize - 1, $operations.Count - 1))]

    Write-Host "Batch $batchNumber/$totalBatches ($($chunk.Count) rows)..." -NoNewline
    $chunkResults = Invoke-D365Batch -BaseUrl $env.url -Token $token -Operations $chunk -Atomic:$Atomic

    for ($j = 0; $j -lt $chunkResults.Count; $j++) {
        $results += [pscustomobject]@{
            Row        = $i + $j + 1
            StatusCode = $chunkResults[$j].StatusCode
            Success    = $chunkResults[$j].Success
            Message    = $chunkResults[$j].Message
        }
    }

    $ok = ($chunkResults | Where-Object { $_.Success }).Count
    Write-Host " $ok/$($chunk.Count) succeeded" -ForegroundColor $(if ($ok -eq $chunk.Count) { 'Green' } else { 'Yellow' })

    if (-not $ContinueOnError -and $ok -lt $chunk.Count) {
        Write-Host "Stopping after failures. Pass -ContinueOnError to process remaining batches." -ForegroundColor Red
        break
    }
}

$stopwatch.Stop()

$succeeded = @($results | Where-Object { $_.Success })
$failed = @($results | Where-Object { -not $_.Success })

Write-Host "`n=== Import summary ===" -ForegroundColor Cyan
Write-Host "Succeeded : $($succeeded.Count)" -ForegroundColor Green
Write-Host "Failed    : $($failed.Count)" -ForegroundColor $(if ($failed.Count) { 'Red' } else { 'Green' })
Write-Host "Elapsed   : $([math]::Round($stopwatch.Elapsed.TotalSeconds, 1))s"
if ($succeeded.Count -gt 0) {
    Write-Host "Throughput: $([math]::Round($succeeded.Count / $stopwatch.Elapsed.TotalSeconds, 1)) rows/sec"
}

if ($failed.Count -gt 0) {
    Write-Host "`nFirst failures:" -ForegroundColor Red
    $failed | Select-Object -First 10 Row, StatusCode, Message | Format-Table -AutoSize -Wrap | Out-String -Width 160 | Write-Host

    if ($ErrorFile) {
        $failed | Export-Csv $ErrorFile -NoTypeInformation -Encoding UTF8
        Write-Host "All failures written to $ErrorFile" -ForegroundColor Yellow
    }
    exit 1
}
