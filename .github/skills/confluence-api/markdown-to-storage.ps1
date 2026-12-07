# Convert a markdown file to Confluence storage-format XHTML, ready for upload-page.ps1.
# Usage: .\markdown-to-storage.ps1 -MarkdownFile <path> -OutFile <path> [-StartMarker <regex>] [-IncludeToc]
#
# Typical round trip for an existing page:
#   .\markdown-to-storage.ps1 -MarkdownFile specs\my-spec.md -OutFile tmp\confluence-update.html -StartMarker '^##\s+Overview\s*$' -IncludeToc
#   .\upload-page.ps1 -PageId 123 -Title "My Page" -HtmlFile tmp\confluence-update.html
#
# -StartMarker drops everything before the first matching line. Files produced by
# confluence-fetch-page.ps1 carry a title + Source link preamble that is a fetch
# artefact, not page content; point the marker at the first real heading to skip it.
#
# The script refuses to write output that is not well-formed XHTML, so a malformed
# conversion cannot reach a live page.
param(
  [Parameter(Mandatory)][string]$MarkdownFile,
  [Parameter(Mandatory)][string]$OutFile,
  [string]$StartMarker = '',
  [switch]$IncludeToc
)

. (Join-Path $PSScriptRoot 'lib-converters.ps1')

if (-not (Test-Path $MarkdownFile)) {
  Write-Host "ERROR: markdown file not found: $MarkdownFile"
  exit 1
}

$md = Get-Content $MarkdownFile -Raw -Encoding UTF8
$html = Convert-MarkdownToStorage $md $StartMarker $IncludeToc.IsPresent

if (-not $html) {
  Write-Host 'ERROR: conversion produced no output'
  exit 1
}

# Well-formedness gate. The ac: and ri: prefixes need declaring for the fragment
# to parse as XML; this wrapper is for validation only and is not written out.
# Select-Xml is used rather than XmlDocument.LoadXml because it is a cmdlet and
# therefore honours -ErrorAction, avoiding try/catch.
$wrapped = '<root xmlns:ac="http://atlassian.com/content" xmlns:ri="http://atlassian.com/resource/identifier">' + $html + '</root>'
$parsed = Select-Xml -Content $wrapped -XPath '//*' -ErrorAction SilentlyContinue -ErrorVariable xmlErr
if ($xmlErr -or -not $parsed) {
  Write-Host 'ERROR: converted output is not well-formed XHTML - not written.'
  if ($xmlErr) { Write-Host $xmlErr }
  exit 1
}

# Unbalanced-tag smoke test on top of the parse, to catch nesting that is legal
# XML but wrong HTML.
$unbalanced = @()
foreach ($t in @('p','table','tbody','tr','th','td','ul','ol','li','blockquote','strong','em','code','a')) {
  $open  = ([regex]::Matches($html, "<$t[ >]")).Count
  $close = ([regex]::Matches($html, "</$t>")).Count
  if ($open -ne $close) { $unbalanced += "$t (open=$open close=$close)" }
}
if ($unbalanced.Count -gt 0) {
  Write-Host 'ERROR: unbalanced tags - not written:'
  $unbalanced | ForEach-Object { Write-Host "  $_" }
  exit 1
}

Set-Content -Path $OutFile -Value $html -Encoding UTF8 -NoNewline

$elements = $parsed.Count
Write-Host "Wrote: $OutFile"
Write-Host "Chars: $($html.Length)  Elements: $elements"
Write-Host ("Tables: {0}  Rows: {1}  Code spans: {2}  Blockquotes: {3}" -f `
  ([regex]::Matches($html,'<table')).Count, `
  ([regex]::Matches($html,'<tr>')).Count, `
  ([regex]::Matches($html,'<code>')).Count, `
  ([regex]::Matches($html,'<blockquote>')).Count)
