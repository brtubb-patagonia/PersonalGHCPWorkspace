# D365 Finance and Operations BYOD/BYODB Query Runner (read-only)
# Usage: powershell -File ".github/skills/d365-byod-sql/run-query.ps1" -Query "SELECT 1"

param(
    [Parameter(Mandatory = $true)]
    [string]$Query,

    [switch]$Csv,

    [ValidateRange(1, 86400)]
    [int]$QueryTimeout = 60
)

$connectionStringVariable = 'D365_BYOD_CONNECTION_STRING'
$connectionString = [Environment]::GetEnvironmentVariable($connectionStringVariable)

if ([string]::IsNullOrWhiteSpace($connectionString)) {
    [Console]::Error.WriteLine("Missing $connectionStringVariable. Set it as a Windows user environment variable and restart VS Code. See .github/skills/d365-byod-sql/SKILL.md.")
    exit 1
}

try {
    $builder = [System.Data.SqlClient.SqlConnectionStringBuilder]::new($connectionString)
}
catch {
    [Console]::Error.WriteLine("The $connectionStringVariable value is not a valid SQL Server connection string: $($_.Exception.Message)")
    exit 1
}

if ([string]::IsNullOrWhiteSpace($builder.DataSource) -or [string]::IsNullOrWhiteSpace($builder.InitialCatalog)) {
    [Console]::Error.WriteLine("The $connectionStringVariable value must include Server and Initial Catalog (Database).")
    exit 1
}

$usesSqlLogin = -not [string]::IsNullOrWhiteSpace($builder.UserID) -and
    -not [string]::IsNullOrWhiteSpace($builder.Password)
$usesIntegratedSecurity = $builder.IntegratedSecurity

if (-not $usesSqlLogin -and -not $usesIntegratedSecurity) {
    [Console]::Error.WriteLine("The $connectionStringVariable value must contain SQL credentials or Integrated Security=true.")
    exit 1
}

$stripped = [regex]::Replace($Query, '--[^\r\n]*', ' ')
$stripped = [regex]::Replace($stripped, '/\*.*?\*/', ' ', 'Singleline')

$blocked = 'INSERT|UPDATE|DELETE|MERGE|TRUNCATE|DROP|ALTER|CREATE|EXEC|EXECUTE|GRANT|REVOKE|DENY|BACKUP|RESTORE|SHUTDOWN|RECONFIGURE|DBCC|WRITETEXT|UPDATETEXT|INTO'
if ($stripped -match "(?is)\b($blocked)\b" -or $stripped -match '(?i)\b(sp|xp)_\w+') {
    [Console]::Error.WriteLine("Blocked: this skill is read-only. Offending keyword: '$($Matches[0])'.")
    exit 2
}

if ($stripped -notmatch '(?is)^\s*(SELECT|WITH|SET\s+NOCOUNT|SET\s+TRANSACTION|DECLARE)\b') {
    [Console]::Error.WriteLine("Blocked: query must begin with SELECT (or WITH / DECLARE / SET). This skill is read-only.")
    exit 2
}

if (-not (Get-Command sqlcmd -ErrorAction SilentlyContinue)) {
    [Console]::Error.WriteLine("sqlcmd was not found. Install SQL Server command-line tools or use the documented workspace VM.")
    exit 1
}

$sqlcmdArgs = @(
    '-S', $builder.DataSource,
    '-d', $builder.InitialCatalog,
    '-Q', $Query,
    '-b',
    '-W',
    '-l', '30',
    '-t', "$QueryTimeout"
)

if ($usesIntegratedSecurity) {
    $sqlcmdArgs += '-E'
}
else {
    $sqlcmdArgs += @('-U', $builder.UserID)
}

if ($builder.Encrypt) {
    $sqlcmdArgs += '-N'
}
if ($builder.TrustServerCertificate) {
    $sqlcmdArgs += '-C'
}
if ($Csv) {
    $sqlcmdArgs += @('-s', ',')
}

$previousSqlcmdPassword = [Environment]::GetEnvironmentVariable('SQLCMDPASSWORD', 'Process')

try {
    if ($usesSqlLogin) {
        [Environment]::SetEnvironmentVariable('SQLCMDPASSWORD', $builder.Password, 'Process')
    }

    $output = & sqlcmd @sqlcmdArgs 2>&1
    $exitCode = $LASTEXITCODE
}
finally {
    [Environment]::SetEnvironmentVariable('SQLCMDPASSWORD', $previousSqlcmdPassword, 'Process')
}

$text = ($output | Out-String)
if ($Csv) {
    $text = ($text -split "`r?`n" | Where-Object { $_ -notmatch '^\s*-+\s*(,\s*-+\s*)*$' }) -join [Environment]::NewLine
}

Write-Host $text

if ($exitCode -ne 0 -and $text -match '(?i)Login failed|Cannot open server|password for the user|not allowed to access|firewall|Client with IP address') {
    [Console]::Error.WriteLine("BYOD connection rejected. Verify the local $connectionStringVariable value, SQL firewall access, and account status.")
    exit 3
}

exit $exitCode
