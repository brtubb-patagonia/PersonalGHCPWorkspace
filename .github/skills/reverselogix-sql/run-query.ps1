# ReverseLogix SQL Query Runner
# Usage: powershell -File ".github/skills/reverselogix-sql/run-query.ps1" -Query "SELECT TOP 10 * FROM v_Orders"

param(
    [Parameter(Mandatory = $true)]
    [string]$Query
)

$server   = $env:REVERSELOGIX_SERVER
$database = $env:REVERSELOGIX_DATABASE
$user     = $env:REVERSELOGIX_USER
$password = $env:REVERSELOGIX_PASSWORD

if (-not $server -or -not $database -or -not $user -or -not $password) {
    Write-Error "Missing one or more REVERSELOGIX_* environment variables. See .github/skills/reverselogix-sql/SKILL.md."
    exit 1
}

sqlcmd -S $server -d $database -U $user -P $password -Q $Query -W
