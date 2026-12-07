[CmdletBinding()]
param()

Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'lib-config.ps1')

$repoRoot = Split-Path -Parent $PSScriptRoot
$errors = [System.Collections.Generic.List[string]]::new()
$warnings = [System.Collections.Generic.List[string]]::new()
$profile = $null

function Add-VerificationError {
    param([string]$Message)
    $errors.Add($Message)
}

function Add-VerificationWarning {
    param([string]$Message)
    $warnings.Add($Message)
}

$required = @(
    'AGENTS.md',
    'README.md',
    'SETUP.md',
    'config\tooling.json',
    'config\patagonia\d365fo-environments.json',
    '.claude\settings.json',
    '.vscode\mcp.json',
    'scripts\lib-config.ps1'
)

foreach ($relativePath in $required) {
    if (-not (Test-Path (Join-Path $repoRoot $relativePath))) {
        Add-VerificationError "Missing required file: $relativePath"
    }
}

try {
    $profile = Get-PersonalToolingProfile
    Write-Host 'Tooling profile loaded successfully.' -ForegroundColor DarkGray
} catch {
    Add-VerificationError "Tooling profile could not be loaded: $($_.Exception.Message)"
}

if (-not $errors.Count) {
    try {
        $registryPath = Resolve-PersonalToolingPath -Path $profile.d365.environmentRegistry
        $registry = Get-Content $registryPath -Raw | ConvertFrom-Json
        if (-not $registry.environments -or $registry.environments.Count -eq 0) {
            Add-VerificationError 'D365 environment registry has no environments.'
        }
        if ($registry.environments | Where-Object { $_.name -eq 'prod' -or $_.tier -eq 'production' }) {
            Add-VerificationError 'Production must not be present in the D365 environment registry.'
        }
    } catch {
        Add-VerificationError "D365 environment registry could not be loaded: $($_.Exception.Message)"
    }
}

$psFiles = Get-ChildItem $repoRoot -Recurse -File -Filter '*.ps1' |
    Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' }

foreach ($file in $psFiles) {
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile(
        $file.FullName,
        [ref]$tokens,
        [ref]$parseErrors
    )
    foreach ($parseError in $parseErrors) {
        $relative = [System.IO.Path]::GetRelativePath($repoRoot, $file.FullName)
        Add-VerificationError "$relative line $($parseError.Extent.StartLineNumber): $($parseError.Message)"
    }
}

$skillDirs = Get-ChildItem (Join-Path $repoRoot '.github\skills') -Directory
foreach ($skillDir in $skillDirs) {
    $skillFile = Join-Path $skillDir.FullName 'SKILL.md'
    if (-not (Test-Path $skillFile)) {
        Add-VerificationError "Skill '$($skillDir.Name)' is missing SKILL.md."
        continue
    }

    $head = Get-Content $skillFile -TotalCount 8
    $nameMatch = [regex]::Match(($head -join "`n"), '(?m)^name:\s*(.+)$')
    if (-not $nameMatch.Success -or $nameMatch.Groups[1].Value.Trim() -ne $skillDir.Name) {
        Add-VerificationError "Skill name does not match directory: $($skillDir.Name)"
    }
}

$optionalTools = @('git', 'az', 'pwsh', 'powershell', 'sqlcmd', 'snowsql', 'npx')
foreach ($tool in $optionalTools) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Add-VerificationWarning "Tool not found on PATH: $tool"
    }
}

if ($profile) {
    if (-not $profile.confluence.personalSpaceUrl) {
        Add-VerificationError 'The Confluence personalSpaceUrl is not configured.'
    }
    if (-not $profile.d365.environmentLayout.ude -or -not $profile.d365.environmentLayout.che) {
        Add-VerificationError 'Both D365 UDE and CHE layouts must be configured.'
    }
    if (-not $profile.d365.developmentModeRegistry) {
        Add-VerificationError 'The D365 development-mode registry configuration is missing.'
    }
    if (-not $profile.d365.udeDetectionRegistry) {
        Add-VerificationError 'The modern D365 UDE detection registry configuration is missing.'
    }

    try {
        $developmentMode = Get-D365DevelopmentMode
        if ($developmentMode) {
            $details = if ($developmentMode.CompatibilityMode -ne $null) {
                "CompatibilityMode=$($developmentMode.CompatibilityMode)"
            } else {
                "XPP config=$($developmentMode.XppConfigPath)"
            }
            Write-Host "Detected D365 development mode: $($developmentMode.Mode) ($details; source=$($developmentMode.Source))." -ForegroundColor DarkGray
        } else {
            Add-VerificationWarning 'D365 development mode could not be detected from the configured legacy or UDE metadata markers.'
        }
    } catch {
        Add-VerificationWarning "D365 development-mode detection failed: $($_.Exception.Message)"
    }

    $claudeSettingsPath = Join-Path $repoRoot '.claude\settings.json'
    if (Test-Path $claudeSettingsPath) {
        try {
            $claudeSettings = Get-Content $claudeSettingsPath -Raw | ConvertFrom-Json
            foreach ($pathKey in @('D365_METADATA_BIN', 'D365_PATD365_EXE')) {
                $configuredPath = $claudeSettings.env.$pathKey
                if ($configuredPath -and -not (Test-Path $configuredPath)) {
                    Add-VerificationWarning "Configured path does not exist locally: $pathKey=$configuredPath"
                }
            }
        } catch {
            Add-VerificationError "Cannot parse .claude/settings.json: $($_.Exception.Message)"
        }
    }
}

Write-Host ""
Write-Host "PowerShell scripts checked: $($psFiles.Count)"
Write-Host "Skills checked: $($skillDirs.Count)"

foreach ($warning in $warnings) {
    Write-Host "WARNING: $warning" -ForegroundColor Yellow
}
foreach ($error in $errors) {
    Write-Host "ERROR: $error" -ForegroundColor Red
}

if ($errors.Count -gt 0) {
    Write-Host "`nVerification failed with $($errors.Count) error(s)." -ForegroundColor Red
    exit 1
}

Write-Host "`nVerification passed with $($warnings.Count) warning(s)." -ForegroundColor Green
exit 0

