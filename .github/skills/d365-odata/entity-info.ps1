# Inspects a D365 data entity: OData exposure, fields, EDM types and keys.
# Usage: pwsh -File ".github/skills/d365-odata/entity-info.ps1" -Entity ReleasedProductsV2 [-Environment uat]
#
# Accepts either the public entity name or the entity set name. When the entity
# is not exposed via OData it falls back to the DataEntities metadata so you can
# tell "not deployed" apart from "deployed but IsPublic = No".

param(
    [Parameter(Mandatory = $true)][string]$Entity,
    [string]$Environment,
    [switch]$FieldsOnly
)

. "$PSScriptRoot\lib-d365odata.ps1"

$env = Get-D365Environment -Name $Environment
$token = Get-D365Token -BaseUrl $env.url

$resolved = Resolve-D365Entity -BaseUrl $env.url -Token $token -Entity $Entity

if (-not $resolved) {
    Write-Host "'$Entity' is not exposed on the OData endpoint of $($env.name)." -ForegroundColor Yellow

    # Distinguish "not deployed" from "deployed but not public".
    $probe = "$($env.url)/metadata/DataEntities?`$filter=Name eq '$Entity'"
    try {
        $dataEntity = Invoke-D365Get -Url $probe -Token $token
        if ($dataEntity.value -and @($dataEntity.value).Count -gt 0) {
            $d = @($dataEntity.value)[0]
            Write-Host "`nFound as a DMF data entity:" -ForegroundColor Cyan
            Write-Host "  Name                 : $($d.Name)"
            Write-Host "  PublicEntityName     : $(if ($d.PublicEntityName) { $d.PublicEntityName } else { '(empty)' })"
            Write-Host "  PublicCollectionName : $(if ($d.PublicCollectionName) { $d.PublicCollectionName } else { '(empty)' })"
            Write-Host "  DataManagementEnabled: $($d.DataManagementEnabled)"
            Write-Host "  IsReadOnly           : $($d.IsReadOnly)"
            Write-Host "`nThe entity is deployed but not OData-enabled. To expose it, set on the AxDataEntityView:" -ForegroundColor Yellow
            Write-Host "  IsPublic = Yes, PublicEntityName, PublicCollectionName - then rebuild and sync."
            exit 3
        }
    } catch { }

    Write-Host "No data entity named '$Entity' exists in this environment." -ForegroundColor Red
    exit 4
}

$meta = $resolved.Metadata

if (-not $FieldsOnly) {
    Write-Host "Environment : $($env.name) ($($env.url))" -ForegroundColor Cyan
    Write-Host "Entity      : $($resolved.EntityName)"
    Write-Host "Entity set  : $($resolved.EntitySetName)"
    Write-Host "Read-only   : $($meta.IsReadOnly)"
    Write-Host "Field count : $(@($meta.Properties).Count)`n"
}

$meta.Properties |
    Select-Object Name, TypeName, IsKey, IsMandatory, IsReadOnly |
    Format-Table -AutoSize | Out-String -Width 140 | Write-Host

$keys = ($meta.Properties | Where-Object { $_.IsKey } | ForEach-Object { $_.Name }) -join ', '
Write-Host "Key fields: $keys" -ForegroundColor Green
