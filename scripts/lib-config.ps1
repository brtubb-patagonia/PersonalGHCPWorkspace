Set-StrictMode -Version Latest

$script:PersonalToolingRepositoryRoot = Split-Path -Parent $PSScriptRoot

function Get-PersonalToolingConfigPath {
    if ($env:PERSONAL_TOOLING_CONFIG) {
        return [System.IO.Path]::GetFullPath($env:PERSONAL_TOOLING_CONFIG)
    }

    return (Join-Path $script:PersonalToolingRepositoryRoot 'config\tooling.json')
}

function Get-PersonalToolingProfile {
    param([string]$Name)

    $configPath = Get-PersonalToolingConfigPath
    if (-not (Test-Path $configPath)) {
        throw "Tooling configuration not found at $configPath"
    }

    $config = Get-Content $configPath -Raw | ConvertFrom-Json
    if (-not $Name) { $Name = $env:PERSONAL_TOOLING_PROFILE }
    if (-not $Name) { $Name = $config.defaultProfile }
    if (-not $Name) {
        throw "No default tooling profile is configured in $configPath"
    }

    $profile = $config.profiles.PSObject.Properties[$Name]
    if ($null -eq $profile) {
        $valid = ($config.profiles.PSObject.Properties.Name) -join ', '
        throw "Unknown tooling profile '$Name'. Valid profiles: $valid"
    }

    return $profile.Value
}

function Resolve-PersonalToolingPath {
    param([Parameter(Mandatory)][string]$Path)

    if ([System.IO.Path]::IsPathRooted($Path)) {
        return [System.IO.Path]::GetFullPath($Path)
    }

    return [System.IO.Path]::GetFullPath(
        (Join-Path $script:PersonalToolingRepositoryRoot $Path)
    )
}

function Get-D365DevelopmentMode {
    param([switch]$Required)

    $profile = Get-PersonalToolingProfile
    $registry = $profile.d365.developmentModeRegistry
    if ($null -eq $registry -or -not $registry.path -or -not $registry.value) {
        if ($Required) {
            throw 'D365 development-mode registry configuration is missing from the tooling profile.'
        }
        return $null
    }

    $properties = Get-ItemProperty -Path $registry.path -ErrorAction SilentlyContinue
    if ($null -eq $properties) {
        if ($Required) {
            throw "D365 development registry key was not found: $($registry.path)"
        }
        return $null
    }

    $value = $properties.PSObject.Properties[$registry.value]
    if ($null -eq $value) {
        if ($Required) {
            throw "D365 development registry value '$($registry.value)' was not found at $($registry.path)."
        }
        return $null
    }

    $compatibilityMode = [int]$value.Value
    $mode = switch ($compatibilityMode) {
        ([int]$registry.udeValue) { 'UDE'; break }
        ([int]$registry.cheValue) { 'CHE'; break }
        default {
            if ($Required) {
                throw "Unknown D365 CompatibilityMode value '$compatibilityMode' at $($registry.path)\$($registry.value). Expected $($registry.udeValue)=UDE or $($registry.cheValue)=CHE."
            }
            return $null
        }
    }

    return [pscustomobject]@{
        Mode = $mode
        CompatibilityMode = $compatibilityMode
        RegistryPath = $registry.path
        RegistryValue = $registry.value
    }
}

