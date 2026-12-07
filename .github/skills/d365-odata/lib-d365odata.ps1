# Shared helpers for the d365-odata skill.
# Dot-source this file: . "$PSScriptRoot\lib-d365odata.ps1"

Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

# These scripts rely on -SkipHttpErrorCheck, which only exists in PowerShell 7+.
# Windows PowerShell 5.1 (what plain `powershell.exe` launches) would otherwise
# fail with a confusing parameter-binding error on every request.
if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw "The d365-odata skill requires PowerShell 7+. Launch scripts with 'pwsh -File ...' rather than 'powershell -File ...'. Detected $($PSVersionTable.PSVersion)."
}

function Get-D365RegistryPath {
    $profile = Get-PersonalToolingProfile
    return (Resolve-PersonalToolingPath -Path $profile.d365.environmentRegistry)
}

function Get-D365Environment {
    <#
        Resolves a friendly environment name from the configured D365 registry.
        Falls back to defaultEnvironment when -Name is omitted.
    #>
    param([string]$Name)

    $registryPath = Get-D365RegistryPath
    if (-not (Test-Path $registryPath)) {
        throw "Environment registry not found at $registryPath"
    }

    $registry = Get-Content $registryPath -Raw | ConvertFrom-Json
    if (-not $Name) { $Name = $registry.defaultEnvironment }

    $target = $registry.environments | Where-Object { $_.name -eq $Name }
    if (-not $target) {
        $valid = ($registry.environments | ForEach-Object { $_.name }) -join ', '
        throw "Unknown environment '$Name'. Valid names: $valid"
    }
    return $target
}

function Get-D365Token {
    <#
        Acquires a delegated bearer token via the Azure CLI. No app registration or
        client secret required - it reuses the signed-in user's session.
    #>
    param([Parameter(Mandatory)][string]$BaseUrl)

    $token = (az account get-access-token --resource $BaseUrl --query accessToken -o tsv 2>&1 | Out-String).Trim()
    if ($token -notmatch '^ey') {
        throw "Could not acquire a token for $BaseUrl.`n$token`n`nRun: az login --scope $BaseUrl/.default"
    }
    return $token
}

function Assert-D365WriteAllowed {
    <#
        Enforces the writePolicy recorded in the configured environment registry.
        'deny' blocks outright; 'ask' requires the caller to pass -ConfirmWrite.
    #>
    param(
        [Parameter(Mandatory)]$Environment,
        [switch]$ConfirmWrite
    )

    switch ($Environment.writePolicy) {
        'deny' {
            throw "Writes to '$($Environment.name)' ($($Environment.displayName)) are blocked by the environment registry's writePolicy=deny."
        }
        'ask' {
            if (-not $ConfirmWrite) {
                throw "Environment '$($Environment.name)' has writePolicy=ask. Re-run with -ConfirmWrite to proceed, or use -DryRun to preview."
            }
        }
    }
}

function Get-D365ResponseText {
    param($Response)
    if ($Response.Content -is [byte[]]) {
        return [System.Text.Encoding]::UTF8.GetString($Response.Content)
    }
    return $Response.Content
}

function Invoke-D365Get {
    <#
        Issues an authenticated GET and returns the decoded response body as an object.
        Surfaces D365's inner error message rather than a bare status code.
    #>
    param(
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][string]$Token
    )

    $headers = @{ Authorization = "Bearer $Token"; Accept = 'application/json' }
    $response = Invoke-WebRequest -Uri $Url -Headers $headers -Method GET -UseBasicParsing -SkipHttpErrorCheck
    $body = Get-D365ResponseText -Response $response

    if ($response.StatusCode -ge 400) {
        $detail = $body
        try { $detail = ($body | ConvertFrom-Json).error.innererror.message } catch { }
        throw "HTTP $($response.StatusCode) from $Url`n$detail"
    }
    return $body | ConvertFrom-Json
}

function Get-D365PublicEntity {
    <#
        Looks up a public entity by its OData entity name, returning field names,
        EDM types and key flags. Returns $null when the entity is not exposed.
    #>
    param(
        [Parameter(Mandatory)][string]$BaseUrl,
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][string]$EntityName
    )

    $url = "$BaseUrl/metadata/PublicEntities?`$filter=Name eq '$EntityName'"
    $result = Invoke-D365Get -Url $url -Token $Token
    if (-not $result.value -or @($result.value).Count -eq 0) { return $null }
    return @($result.value)[0]
}

function Resolve-D365Entity {
    <#
        Accepts either a public entity name or an entity set/collection name and
        resolves both forms plus metadata.
    #>
    param(
        [Parameter(Mandatory)][string]$BaseUrl,
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][string]$Entity
    )

    $meta = Get-D365PublicEntity -BaseUrl $BaseUrl -Token $Token -EntityName $Entity
    if (-not $meta) {
        $url = "$BaseUrl/metadata/PublicEntities?`$filter=EntitySetName eq '$Entity'"
        $result = Invoke-D365Get -Url $url -Token $Token
        if ($result.value -and @($result.value).Count -gt 0) { $meta = @($result.value)[0] }
    }
    if (-not $meta) { return $null }

    return [pscustomobject]@{
        EntityName    = $meta.Name
        EntitySetName = $meta.EntitySetName
        Metadata      = $meta
    }
}

function ConvertTo-D365Value {
    <#
        Coerces a CSV string into the JSON type implied by the entity's EDM type.
        Empty strings become $null so D365 treats them as "not supplied".
    #>
    param([string]$Value, [string]$EdmType)

    if ($null -eq $Value -or $Value -eq '') { return $null }

    switch -Wildcard ($EdmType) {
        'Edm.Int*'    { return [int64]$Value }
        'Edm.Decimal' { return [decimal]$Value }
        'Edm.Double'  { return [double]$Value }
        'Edm.Single'  { return [double]$Value }
        'Edm.Boolean' {
            if ($Value -in @('1', 'Yes', 'yes', 'TRUE')) { return $true }
            if ($Value -in @('0', 'No', 'no', 'FALSE')) { return $false }
            return [bool]::Parse($Value)
        }
        'Edm.DateTimeOffset' {
            $parsed = [datetime]::Parse($Value, [cultureinfo]::InvariantCulture)
            return $parsed.ToString('yyyy-MM-ddTHH:mm:ssZ')
        }
        'Edm.Date' {
            $parsed = [datetime]::Parse($Value, [cultureinfo]::InvariantCulture)
            return $parsed.ToString('yyyy-MM-dd')
        }
        default { return $Value }
    }
}

function Read-D365BatchResponse {
    <#
        Splits a multipart batch response into per-operation status codes and
        error messages, preserving submission order.
    #>
    param(
        [Parameter(Mandatory)][string]$ResponseText,
        [Parameter(Mandatory)][int]$OperationCount
    )

    $results = @()
    # Each sub-response starts with a status line; capture through to the next one.
    $found = [regex]::Matches($ResponseText, 'HTTP/1\.1 (\d{3})[^\r\n]*\r?\n(.*?)(?=HTTP/1\.1 \d{3}|\z)', 'Singleline')

    foreach ($m in $found) {
        $status = [int]$m.Groups[1].Value
        $segment = $m.Groups[2].Value
        $message = $null

        if ($status -ge 400) {
            $jsonMatch = [regex]::Match($segment, '\{.*\}', 'Singleline')
            if ($jsonMatch.Success) {
                try {
                    $err = $jsonMatch.Value | ConvertFrom-Json
                    $message = $err.error.innererror.message
                    if (-not $message) { $message = $err.error.message }
                } catch {
                    $message = $jsonMatch.Value.Substring(0, [Math]::Min(300, $jsonMatch.Value.Length))
                }
            }
            if (-not $message) { $message = "HTTP $status" }
        }

        $results += [pscustomobject]@{
            StatusCode = $status
            Success    = ($status -lt 400)
            Message    = $message
        }
    }

    if ($results.Count -ne $OperationCount) {
        Write-Warning "Batch returned $($results.Count) sub-responses for $OperationCount operations; results may be misaligned."
    }
    return $results
}

function Invoke-D365Batch {
    <#
        Sends a set of write operations in a single $batch request.

        Each operation is wrapped in its own changeset so failures are isolated
        per row. Use -Atomic to place every operation in one changeset instead,
        making the whole chunk all-or-nothing.

        $Operations: array of @{ Method; Url; Body }
        Returns one result object per operation, in order.
    #>
    param(
        [Parameter(Mandatory)][string]$BaseUrl,
        [Parameter(Mandatory)][string]$Token,
        [Parameter(Mandatory)][array]$Operations,
        [switch]$Atomic
    )

    $batchId = "batch_$([guid]::NewGuid())"
    $nl = "`r`n"
    $sb = [System.Text.StringBuilder]::new()

    function Add-Operation {
        param($Builder, $Op, $ContentId, $Newline)
        [void]$Builder.Append("Content-Type: application/http$Newline")
        [void]$Builder.Append("Content-Transfer-Encoding: binary$Newline")
        [void]$Builder.Append("Content-ID: $ContentId$Newline$Newline")
        [void]$Builder.Append("$($Op.Method) $($Op.Url) HTTP/1.1$Newline")
        [void]$Builder.Append("Content-Type: application/json;odata.metadata=minimal$Newline")
        [void]$Builder.Append("Accept: application/json$Newline")
        if ($Op.Method -eq 'PATCH') {
            # Required for upsert-by-key: without it D365 rejects an unmatched key.
            [void]$Builder.Append("If-Match: *$Newline")
        }
        [void]$Builder.Append($Newline)
        [void]$Builder.Append(($Op.Body | ConvertTo-Json -Depth 5 -Compress))
        [void]$Builder.Append($Newline)
    }

    if ($Atomic) {
        $changesetId = "changeset_$([guid]::NewGuid())"
        [void]$sb.Append("--$batchId$nl")
        [void]$sb.Append("Content-Type: multipart/mixed; boundary=$changesetId$nl$nl")
        for ($i = 0; $i -lt $Operations.Count; $i++) {
            [void]$sb.Append("--$changesetId$nl")
            Add-Operation -Builder $sb -Op $Operations[$i] -ContentId ($i + 1) -Newline $nl
        }
        [void]$sb.Append("--$changesetId--$nl")
    }
    else {
        for ($i = 0; $i -lt $Operations.Count; $i++) {
            $changesetId = "changeset_$([guid]::NewGuid())"
            [void]$sb.Append("--$batchId$nl")
            [void]$sb.Append("Content-Type: multipart/mixed; boundary=$changesetId$nl$nl")
            [void]$sb.Append("--$changesetId$nl")
            Add-Operation -Builder $sb -Op $Operations[$i] -ContentId ($i + 1) -Newline $nl
            [void]$sb.Append("--$changesetId--$nl")
        }
    }
    [void]$sb.Append("--$batchId--$nl")

    $headers = @{ Authorization = "Bearer $Token" }
    $response = Invoke-WebRequest -Uri "$BaseUrl/data/`$batch" -Method POST -Headers $headers `
        -ContentType "multipart/mixed; boundary=$batchId" -Body $sb.ToString() `
        -UseBasicParsing -SkipHttpErrorCheck

    $text = Get-D365ResponseText -Response $response

    if ($response.StatusCode -ge 400) {
        throw "Batch request failed with HTTP $($response.StatusCode).`n$($text.Substring(0, [Math]::Min(800, $text.Length)))"
    }

    return Read-D365BatchResponse -ResponseText $text -OperationCount $Operations.Count
}
