# D365FO UAT AXDB Query Runner (read-only)
# Usage: powershell -File ".github/skills/d365-uat-sql/run-query.ps1" -Query "SELECT TOP 10 * FROM INVENTTABLE WITH (NOLOCK)"

param(
    [Parameter(Mandatory = $true)]
    [string]$Query,

    [switch]$Csv,

    [int]$QueryTimeout = 60
)

$keys = 'D365_UAT_SQL_SERVER', 'D365_UAT_SQL_DATABASE', 'D365_UAT_SQL_USER', 'D365_UAT_SQL_PASSWORD'
$config = @{}

# A git-ignored creds.local beside this script wins over environment variables, so a refreshed
# JIT grant can be picked up without restarting VS Code.
$credFile = Join-Path $PSScriptRoot 'creds.local'
if (Test-Path $credFile) {
    foreach ($line in Get-Content $credFile) {
        if ($line -match '^\s*([A-Za-z0-9_]+)\s*=\s*(.+?)\s*$') {
            $config[$Matches[1].ToUpper()] = $Matches[2]
        }
    }
}

foreach ($key in $keys) {
    if (-not $config[$key]) { $config[$key] = [Environment]::GetEnvironmentVariable($key) }
}

$missing = @($keys | Where-Object { -not $config[$_] })
if ($missing.Count -gt 0) {
    [Console]::Error.WriteLine("Missing connection details: $($missing -join ', ')")
    [Console]::Error.WriteLine("Set them as environment variables or in $credFile. See .github/skills/d365-uat-sql/SKILL.md.")
    exit 1
}

# Read-only guard. The JIT login itself can write, so the restriction is enforced here.
$stripped = [regex]::Replace($Query, '--[^\r\n]*', ' ')
$stripped = [regex]::Replace($stripped, '/\*.*?\*/', ' ', 'Singleline')

$blocked = 'INSERT|UPDATE|DELETE|MERGE|TRUNCATE|DROP|ALTER|CREATE|EXEC|EXECUTE|GRANT|REVOKE|DENY|BACKUP|RESTORE|SHUTDOWN|RECONFIGURE|DBCC|WRITETEXT|UPDATETEXT'
if ($stripped -match "(?is)\b($blocked)\b" -or $stripped -match '(?i)\b(sp|xp)_\w+') {
    [Console]::Error.WriteLine("Blocked: this skill is read-only and only permits SELECT statements. Offending keyword: '$($Matches[0])'.")
    exit 2
}

if ($stripped -notmatch '(?is)^\s*(SELECT|WITH|SET\s+NOCOUNT|SET\s+TRANSACTION|DECLARE)\b') {
    [Console]::Error.WriteLine("Blocked: query must begin with SELECT (or WITH / DECLARE / SET NOCOUNT). This skill is read-only.")
    exit 2
}

$sqlcmdArgs = @(
    '-S', $config['D365_UAT_SQL_SERVER']
    '-d', $config['D365_UAT_SQL_DATABASE']
    '-U', $config['D365_UAT_SQL_USER']
    '-P', $config['D365_UAT_SQL_PASSWORD']
    '-Q', $Query
    '-b'                        # non-zero exit code on SQL error
    '-W'                        # strip trailing whitespace
    '-l', '30'                  # login timeout
    '-t', "$QueryTimeout"
)
if ($Csv) { $sqlcmdArgs += @('-s', ',') }

$output = & sqlcmd @sqlcmdArgs 2>&1
$exitCode = $LASTEXITCODE

$text = ($output | Out-String)

# sqlcmd underlines headers with a dashes row, which is not valid CSV.
if ($Csv) {
    $text = ($text -split "`r?`n" | Where-Object { $_ -notmatch '^\s*-+\s*(,\s*-+\s*)*$' }) -join [Environment]::NewLine
}

Write-Host $text

if ($exitCode -ne 0 -and $text -match '(?i)Login failed|Cannot open server|password for the user|not allowed to access|firewall|Client with IP address') {
    [Console]::Error.WriteLine("Connection rejected - the JIT database access grant has most likely expired, or your IP changed. Request a new grant and update the credentials.")
    exit 3
}

exit $exitCode
