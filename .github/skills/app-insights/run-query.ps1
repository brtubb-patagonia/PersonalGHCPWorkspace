# D365FO Application Insights KQL runner (read-only by nature - KQL cannot modify data)
# Usage: powershell -File ".github/skills/app-insights/run-query.ps1" -Query "customEvents | take 10" [-Environment prod] [-Since 2h]

param(
    [string]$Query,

    [string]$QueryFile,

    [ValidateSet('prod', 'nonprod', 'test')]
    [string]$Environment = 'prod',

    # Look-back window ending now: 30m, 2h, 7d. Ignored when -StartTime is given.
    [string]$Since = '1d',

    # Explicit UTC window, e.g. 2026-11-24T18:00:00Z
    [string]$StartTime,
    [string]$EndTime,

    [switch]$Csv,
    [switch]$Json,

    # Write CSV to this path instead of printing rows
    [string]$OutFile
)

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

$profile = Get-PersonalToolingProfile
$configuredEnvironment = $profile.appInsights.environments.PSObject.Properties[$Environment]
if ($null -eq $configuredEnvironment) {
    [Console]::Error.WriteLine("App Insights environment '$Environment' is not configured for this tooling profile.")
    exit 1
}
$res = @{
    App = $configuredEnvironment.Value.app
    Rg = $configuredEnvironment.Value.resourceGroup
    Sub = $configuredEnvironment.Value.subscription
}

if ($QueryFile) {
    if (-not (Test-Path $QueryFile)) { [Console]::Error.WriteLine("Query file not found: $QueryFile"); exit 1 }
    $Query = Get-Content $QueryFile -Raw
}
if (-not $Query) { [Console]::Error.WriteLine('Provide -Query or -QueryFile.'); exit 1 }

# A separate az config dir keeps the T1 login apart from the normal account the other skills use.
$configDir = [Environment]::GetEnvironmentVariable('APPINSIGHTS_AZURE_CONFIG_DIR', 'User')
if (-not $configDir) { $configDir = $env:APPINSIGHTS_AZURE_CONFIG_DIR }
if (-not $configDir) { $configDir = Join-Path $HOME '.azure-t1' }
if (-not (Test-Path $configDir)) {
    [Console]::Error.WriteLine("Azure CLI config dir not found: $configDir")
    [Console]::Error.WriteLine("Sign in with your T1 account first - see .github/skills/app-insights/SKILL.md.")
    exit 1
}
$env:AZURE_CONFIG_DIR = $configDir

# az defaults the end time to start + 1h, so always send both ends explicitly.
$now = (Get-Date).ToUniversalTime()
if ($StartTime) {
    $start = $StartTime
    $end = if ($EndTime) { $EndTime } else { $now.ToString('yyyy-MM-ddTHH:mm:ssZ') }
} else {
    if ($Since -notmatch '^\s*(\d+)\s*([mhd])\s*$') { [Console]::Error.WriteLine("-Since must look like 30m, 2h or 7d. Got '$Since'."); exit 1 }
    $n = [int]$Matches[1]
    $span = switch ($Matches[2]) { 'm' { New-TimeSpan -Minutes $n } 'h' { New-TimeSpan -Hours $n } 'd' { New-TimeSpan -Days $n } }
    $start = $now.Subtract($span).ToString('yyyy-MM-ddTHH:mm:ssZ')
    $end = $now.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

# Pass the query via @file: PowerShell 5.1 mangles embedded double quotes when calling az.cmd.
$queryPath = Join-Path $env:TEMP ("aiq-" + [guid]::NewGuid().ToString('N') + '.kql')
[IO.File]::WriteAllText($queryPath, $Query, (New-Object System.Text.UTF8Encoding($false)))

$raw = az monitor app-insights query --subscription $res.Sub --app $res.App -g $res.Rg `
    --start-time $start --end-time $end --analytics-query "@$queryPath" -o json 2>&1
$exitCode = $LASTEXITCODE
Remove-Item $queryPath -ErrorAction SilentlyContinue
# Stringify so az stderr lines print as plain text, not PowerShell NativeCommandError records.
$text = (($raw | ForEach-Object { "$_" }) -join [Environment]::NewLine)

if ($exitCode -ne 0) {
    [Console]::Error.WriteLine($text.Trim())
    if ($text -match "(?i)az login|AADSTS|expired|refresh token|InvalidAuthenticationToken|No subscription found|Please run") {
        [Console]::Error.WriteLine("Auth failed - the T1 sign-in has expired or its password rolled. Re-run the sign-in step in .github/skills/app-insights/SKILL.md.")
        exit 3
    }
    if ($text -match '(?i)AuthorizationFailed|Forbidden|does not have authorization') {
        [Console]::Error.WriteLine("Access denied - the T1 account lacks Reader on $($res.App), or a time-limited role needs activating.")
        exit 3
    }
    if ($text -match 'BadArgumentError') {
        [Console]::Error.WriteLine("This is a KQL syntax/semantic error - the API gives no detail. Common causes: a reserved word as a column alias (e.g. last=), or an unknown column. Paste the query into the portal Logs blade for the exact error.")
        exit 2
    }
    exit $exitCode
}

$result = $text | ConvertFrom-Json
$table = $result.tables[0]
$cols = @($table.columns | ForEach-Object { $_.name })

$rows = foreach ($r in $table.rows) {
    $o = [ordered]@{}
    for ($i = 0; $i -lt $cols.Count; $i++) {
        $v = $r[$i]
        if ($v -is [datetime]) {
            if ($v.Kind -eq [DateTimeKind]::Local) { $v = $v.ToUniversalTime() }
            $v = $v.ToString('yyyy-MM-ddTHH:mm:ssZ')
        } elseif ($v -isnot [string] -and $null -ne $v -and $v -isnot [ValueType]) {
            $v = $v | ConvertTo-Json -Compress -Depth 10
        }
        $o[$cols[$i]] = $v
    }
    [pscustomobject]$o
}
$rows = @($rows)

$footer = "$($rows.Count) rows | $Environment ($($res.App)) | $start -> $end (UTC)"

if ($OutFile) {
    $rows | Export-Csv -Path $OutFile -NoTypeInformation -Encoding UTF8
    Write-Host "Saved $OutFile"
    Write-Host $footer
} elseif ($Json) {
    if ($rows.Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject $rows -Depth 10 }
} elseif ($Csv) {
    $rows | ConvertTo-Csv -NoTypeInformation
} else {
    if ($rows.Count -gt 0) { $rows | Format-Table -AutoSize | Out-String -Width 4096 | Write-Host }
    Write-Host $footer
}
exit 0
