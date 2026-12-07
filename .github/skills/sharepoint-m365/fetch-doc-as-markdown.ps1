# Fetch a SharePoint/OneDrive Word doc and convert it to plain markdown text.
# Requires PowerShell 7 (pwsh) and Microsoft.Graph.Sites + Microsoft.Graph.Files modules.
# Usage: pwsh -File fetch-doc-as-markdown.ps1 -Url <sharepoint-url> -OutFile <output.md>

param(
    [Parameter(Mandatory)][string]$Url,
    [Parameter(Mandatory)][string]$OutFile
)

. (Join-Path $PSScriptRoot '..\..\..\scripts\lib-config.ps1')

$profile = Get-PersonalToolingProfile
Connect-MgGraph -NoWelcome -ErrorAction SilentlyContinue

# Resolve SharePoint URL to a drive item via Graph sharing token
$cleanUrl  = $Url.Split('?')[0]
$bytes     = [System.Text.Encoding]::UTF8.GetBytes($cleanUrl)
$b64       = [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+','-').Replace('/','_')
$token     = "u!$b64"

try {
    $item = Invoke-MgGraphRequest -Method GET "https://graph.microsoft.com/v1.0/shares/$token/driveItem" -ErrorAction Stop
} catch {
    # Fall back to the configured drive for sites that do not resolve by sharing token.
    $driveId  = $profile.sharePoint.fallbackDriveId
    $decoded  = [Uri]::UnescapeDataString(([Uri]$Url).AbsolutePath)
    $m        = [regex]::Match($decoded, '/Shared\s+Documents/(.+)', 'IgnoreCase')
    if (-not $m.Success) { Write-Error "Cannot parse SharePoint path from URL: $Url"; exit 1 }
    $filePath = $m.Groups[1].Value
    try {
        $item = Invoke-MgGraphRequest -Method GET "https://graph.microsoft.com/v1.0/drives/$driveId/root:/$([Uri]::EscapeDataString($filePath))" -ErrorAction Stop
    } catch {
        Write-Error "Could not resolve SharePoint item: $_"; exit 1
    }
}

$driveId = $item.parentReference.driveId
$itemId  = $item.id
$name    = $item.name

# Download DOCX to a temp file
$tmpDocx = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "$itemId.docx")
try {
    Invoke-MgGraphRequest -Method GET "https://graph.microsoft.com/v1.0/drives/$driveId/items/$itemId/content" -OutputFilePath $tmpDocx -ErrorAction Stop
} catch {
    Write-Error "Could not download file: $_"; exit 1
}

# Extract text from DOCX (ZIP containing word/document.xml)
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip   = [System.IO.Compression.ZipFile]::OpenRead($tmpDocx)
$entry = $zip.Entries | Where-Object { $_.FullName -eq 'word/document.xml' } | Select-Object -First 1
if (-not $entry) { $zip.Dispose(); Remove-Item $tmpDocx -Force; Write-Error "No document.xml in DOCX"; exit 1 }
$reader = [System.IO.StreamReader]::new($entry.Open())
$xml    = $reader.ReadToEnd()
$reader.Close()
$zip.Dispose()
Remove-Item $tmpDocx -Force

# Convert tables to simple markdown rows: extract cell text, separate cells with |
$xml = [regex]::Replace($xml, '<w:tbl[ >].*?</w:tbl>', {
    $tbl    = $args[0].Value
    $rows   = [regex]::Matches($tbl, '<w:tr[ >].*?</w:tr>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
    $mdRows = foreach ($row in $rows) {
        $cells = [regex]::Matches($row.Value, '<w:tc[ >].*?</w:tc>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
        $parts = foreach ($cell in $cells) {
            $tParts = [regex]::Matches($cell.Value, '<w:t[^>]*>(.*?)</w:t>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
            $cellText = ($tParts | ForEach-Object { $_.Groups[1].Value }) -join ''
            $cellText = [regex]::Replace($cellText, '<[^>]+>', '')
            $cellText = $cellText -replace '&amp;','&' -replace '&lt;','<' -replace '&gt;','>' -replace '&quot;','"' -replace '&apos;',"'"
            $cellText.Trim()
        }
        '| ' + ($parts -join ' | ') + ' |'
    }
    "`n" + ($mdRows -join "`n") + "`n"
}, [System.Text.RegularExpressions.RegexOptions]::Singleline)

# Parse non-table paragraphs with heading detection
$paragraphs = [regex]::Matches($xml, '<w:p[ >].*?</w:p>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
$lines = [System.Collections.Generic.List[string]]::new()

foreach ($para in $paragraphs) {
    $p = $para.Value

    # Detect heading level from pStyle
    $styleMatch = [regex]::Match($p, '<w:pStyle w:val="Heading(\d+)"')
    $level = if ($styleMatch.Success) { [int]$styleMatch.Groups[1].Value } else { 0 }

    # Detect bold run
    $hasBold = $p -match '<w:b/>' -or $p -match '<w:b w:val="true"'

    # Extract all text runs
    $textParts = [regex]::Matches($p, '<w:t[^>]*>(.*?)</w:t>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
    $text = ($textParts | ForEach-Object { $_.Groups[1].Value }) -join ''
    $text = $text -replace '&amp;','&' -replace '&lt;','<' -replace '&gt;','>' -replace '&quot;','"' -replace '&apos;',"'"
    $text = [regex]::Replace($text, '<[^>]+>', '').Trim()  # strip any leaked XML tags

    if ([string]::IsNullOrWhiteSpace($text)) { continue }

    if ($level -gt 0) {
        $lines.Add('#' * $level + ' ' + $text)
    } elseif ($hasBold -and $text.Length -lt 120) {
        $lines.Add("**$text**")
    } else {
        $lines.Add($text)
    }
}

# Also emit converted tables (already in $xml as markdown rows)
$tableLines = [regex]::Matches($xml, '^\|.*\|$', [System.Text.RegularExpressions.RegexOptions]'Multiline')
# Interleave tables with paragraphs by rebuilding from the xml order
# Simpler: just append tables after paragraph content isn't ideal - reconstruct full flow

# Rebuild in document order by replacing <w:p> content with markers then interleaving
$allContent = [System.Collections.Generic.List[string]]::new()

# Re-process: combine table rows and paragraph lines in document order
$tokens = [regex]::Matches($xml,
    '(<w:p[ >].*?</w:p>|(?m)^\|[^\n]+\|(?:\n\|[^\n]+\|)*)',
    [System.Text.RegularExpressions.RegexOptions]'Singleline,Multiline')

$allContent = [System.Collections.Generic.List[string]]::new()
foreach ($tok in $tokens) {
    $t = $tok.Value
    if ($t.StartsWith('<w:p')) {
        $styleMatch = [regex]::Match($t, '<w:pStyle w:val="Heading(\d+)"')
        $level      = if ($styleMatch.Success) { [int]$styleMatch.Groups[1].Value } else { 0 }
        $hasBold    = $t -match '<w:b/>' -or $t -match '<w:b w:val="true"'
        $tParts     = [regex]::Matches($t, '<w:t[^>]*>(.*?)</w:t>', [System.Text.RegularExpressions.RegexOptions]::Singleline)
        $text       = ($tParts | ForEach-Object { $_.Groups[1].Value }) -join ''
        $text       = $text -replace '&amp;','&' -replace '&lt;','<' -replace '&gt;','>' -replace '&quot;','"' -replace '&apos;',"'"
        $text       = [regex]::Replace($text, '<[^>]+>', '').Trim()
        if ([string]::IsNullOrWhiteSpace($text)) { continue }
        if ($level -gt 0)                              { $allContent.Add('#' * $level + ' ' + $text) }
        elseif ($hasBold -and $text.Length -lt 120)   { $allContent.Add("**$text**") }
        else                                           { $allContent.Add($text) }
    } elseif ($t.TrimStart().StartsWith('|')) {
        # Markdown table rows from converted <w:tbl>
        $tableRows = $t.Trim() -split "`n"
        if ($tableRows.Count -gt 1) {
            # Insert header separator after first row
            $allContent.Add($tableRows[0])
            $cols = ([regex]::Matches($tableRows[0], '\|')).Count - 1
            $allContent.Add(('|---' * $cols) + '|')
            $tableRows[1..($tableRows.Count-1)] | ForEach-Object { $allContent.Add($_) }
        } else {
            $allContent.Add($t.Trim())
        }
    }
}

$md = $allContent -join "`n`n"
$md = [regex]::Replace($md, '\n{3,}', "`n`n").Trim()

[System.IO.File]::WriteAllText($OutFile, $md, [System.Text.Encoding]::UTF8)
Write-Host "Saved: $OutFile ($name)"
