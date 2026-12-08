# Regression tests for lib-converters.ps1. No network access required.
# Usage: powershell -File ".github/skills/confluence-api/test-converters.ps1"
# Exits 1 if any assertion fails.

. (Join-Path $PSScriptRoot 'lib-converters.ps1')

$script:fails = 0
$script:runs  = 0

function Assert-Contains([string]$name, [string]$haystack, [string]$needle) {
    $script:runs++
    if ($haystack.Contains($needle)) { Write-Host "  PASS  $name" }
    else {
        $script:fails++
        Write-Host "  FAIL  $name"
        Write-Host "        expected to find: $needle"
        Write-Host "        actual:           $haystack"
    }
}

function Assert-NotContains([string]$name, [string]$haystack, [string]$needle) {
    $script:runs++
    if ($haystack.Contains($needle)) {
        $script:fails++
        Write-Host "  FAIL  $name"
        Write-Host "        should not contain: $needle"
    }
    else { Write-Host "  PASS  $name" }
}

function Assert-Equal([string]$name, [string]$actual, [string]$expected) {
    $script:runs++
    if ($actual -ceq $expected) { Write-Host "  PASS  $name" }
    else {
        $script:fails++
        Write-Host "  FAIL  $name"
        Write-Host "        expected: [$expected]"
        Write-Host "        actual:   [$actual]"
    }
}

Write-Host 'Storage -> markdown'

# A self-closing macro must not swallow the content that follows it. This was
# the single defect behind both the 'code bodies vanish' and the 'headings in
# layouts vanish' symptoms.
$s = @'
<ac:structured-macro ac:name="toc" ac:schema-version="1" ac:macro-id="a1" />
<h1>Heading One</h1>
<p>Intro paragraph.</p>
<ac:layout><ac:layout-section ac:type="single"><ac:layout-cell>
<h2>Context &amp; Background</h2>
<ac:structured-macro ac:name="code" ac:schema-version="1">
<ac:parameter ac:name="language">sql</ac:parameter>
<ac:plain-text-body><![CDATA[SELECT * FROM T WHERE d > TO_TIMESTAMP_NTZ(?);]]></ac:plain-text-body>
</ac:structured-macro>
<h2>Data Flow</h2>
</ac:layout-cell></ac:layout-section></ac:layout>
'@
$md = Convert-StorageToMarkdown $s
Assert-Contains 'self-closing toc does not eat the h1' $md '# Heading One'
Assert-Contains 'self-closing toc does not eat the intro' $md 'Intro paragraph.'
Assert-Contains 'heading inside layout survives' $md '## Context & Background'
Assert-Contains 'heading after code macro survives' $md '## Data Flow'
Assert-Contains 'code macro body survives' $md 'SELECT * FROM T WHERE d > TO_TIMESTAMP_NTZ(?);'
Assert-Contains 'code macro language survives' $md '```sql'
Assert-NotContains 'toc macro itself is dropped' $md 'ac:name'

# A macro nested inside another macro must not truncate the outer match.
$s = '<ac:structured-macro ac:name="info"><ac:rich-text-body><p>Before.</p><ac:structured-macro ac:name="code"><ac:plain-text-body><![CDATA[nested code]]></ac:plain-text-body></ac:structured-macro><p>After.</p></ac:rich-text-body></ac:structured-macro><p>Outside.</p>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'nested macro - text before survives' $md 'Before.'
Assert-Contains 'nested macro - inner code survives' $md 'nested code'
Assert-Contains 'nested macro - text after survives' $md 'After.'
Assert-Contains 'nested macro - following content survives' $md 'Outside.'

# Macro types the old converter dropped wholesale.
$s = '<ac:structured-macro ac:name="expand"><ac:parameter ac:name="title">More detail</ac:parameter><ac:rich-text-body><p>Hidden content.</p></ac:rich-text-body></ac:structured-macro>'
Assert-Contains 'expand body survives' (Convert-StorageToMarkdown $s) 'Hidden content.'

$s = '<ac:structured-macro ac:name="panel"><ac:parameter ac:name="title">Decision</ac:parameter><ac:rich-text-body><p>Panel body.</p></ac:rich-text-body></ac:structured-macro>'
Assert-Contains 'panel body survives' (Convert-StorageToMarkdown $s) 'Panel body.'

$s = '<p>State: <ac:structured-macro ac:name="status"><ac:parameter ac:name="colour">Green</ac:parameter><ac:parameter ac:name="title">APPROVED</ac:parameter></ac:structured-macro></p>'
Assert-Contains 'status lozenge text survives' (Convert-StorageToMarkdown $s) 'APPROVED'

$s = '<ac:structured-macro ac:name="somethingnew"><ac:rich-text-body><p>Unknown macro body.</p></ac:rich-text-body></ac:structured-macro>'
Assert-Contains 'unknown macro body is kept, not dropped' (Convert-StorageToMarkdown $s) 'Unknown macro body.'

# Images: the filename is the only thing that makes the image recoverable.
$s = '<ac:image ac:align="center"><ri:attachment ri:filename="architecture.png" /><ac:caption><p>System view</p></ac:caption></ac:image>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'image filename survives' $md 'architecture.png'
Assert-Contains 'image caption becomes alt text' $md '![System view]'

# Nested lists keep their depth.
$s = '<ul><li><p>Top</p><ul><li><p>Child</p></li></ul></li><li><p>Second</p></li></ul>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'top level list item' $md '- Top'
Assert-Contains 'nested list item is indented' $md '  - Child'
Assert-Contains 'sibling list item' $md '- Second'

# Ordered list numbering.
$s = '<ol><li><p>First</p></li><li><p>Second</p></li></ol>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'ordered list numbers from 1' $md '1. First'
Assert-Contains 'ordered list increments' $md '2. Second'

# Task lists.
$s = '<ac:task-list><ac:task><ac:task-id>1</ac:task-id><ac:task-status>complete</ac:task-status><ac:task-body>Done item</ac:task-body></ac:task><ac:task><ac:task-status>incomplete</ac:task-status><ac:task-body>Open item</ac:task-body></ac:task></ac:task-list>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'completed task renders checked' $md '- [x] Done item'
Assert-Contains 'open task renders unchecked' $md '- [ ] Open item'
Assert-NotContains 'task status text does not leak' $md 'complete Done'

# Tables: a pipe in a cell must not add a phantom column.
$s = '<table><tbody><tr><th><p>A</p></th><th><p>B</p></th></tr><tr><td><p>pipe | inside</p></td><td><p>plain</p></td></tr></tbody></table>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'table pipe in cell is escaped' $md 'pipe \| inside'
$rowLine = @($md -split "`n" | Where-Object { $_ -like '*pipe*' })[0]
Assert-Equal 'table row keeps 2 columns' ([string]([regex]::Matches($rowLine, '(?<!\\)\|').Count)) '3'

# Entities that XML does not define must not break the parse.
$s = '<p>Ampersand &amp; nbsp&nbsp;gap &rsquo;quote&rsquo; dash &mdash; arrow &rarr; done.</p>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'named entity page still converts' $md 'Ampersand & nbsp'
Assert-Contains 'entity text after nbsp survives' $md 'done.'
Assert-NotContains 'no raw entity left behind' $md '&rsquo;'

# Angle brackets inside inline code must survive the trip out.
$s = '<p>Use <code>WHERE Id = &lt;value&gt;</code> here.</p>'
Assert-Contains 'inline code angle brackets decoded' (Convert-StorageToMarkdown $s) '`WHERE Id = <value>`'

# A single space between two inline elements is a real space, not insignificant
# whitespace. XmlDocument discards it unless PreserveWhitespace is set.
$s = '<p><strong>Upsert key:</strong> <code>ReturnDetailId</code> - passes through.</p>'
Assert-Contains 'space between strong and code is kept' (Convert-StorageToMarkdown $s) '**Upsert key:** `ReturnDetailId`'
$s = '<p><code>a</code> <code>b</code></p>'
Assert-Contains 'space between two code spans is kept' (Convert-StorageToMarkdown $s) '`a` `b`'
$s = '<p>See <a href="http://x/y">the doc</a> for more.</p>'
Assert-Contains 'spaces around a link are kept' (Convert-StorageToMarkdown $s) 'See [the doc](http://x/y) for more.'
# Indentation between block elements is markup, not content.
$s = "<p>One</p>`n   <p>Two</p>"
Assert-NotContains 'block indentation does not become a stray space line' (Convert-StorageToMarkdown $s) "`n `n"

# Malformed body falls back instead of failing, and the fallback does not
# swallow content either.
$s = '<p>Unclosed <b>bold<p>Next</p><ac:structured-macro ac:name="toc" /><h2>Still Here</h2><ac:structured-macro ac:name="code"><ac:plain-text-body><![CDATA[kept code]]></ac:plain-text-body></ac:structured-macro>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'fallback keeps heading after self-closing macro' $md 'Still Here'
Assert-Contains 'fallback keeps code body' $md 'kept code'

# Attached file cards. The filename lives in <ri:attachment> inside a parameter,
# so the macro's InnerText is empty - it must be dug out of the child element.
$s = '<p class="media-group"><ac:structured-macro ac:name="view-file" ac:schema-version="1"><ac:parameter ac:name="name"><ri:attachment ri:filename="Fw_ Current pricing rules.eml" ri:version-at-save="1" /></ac:parameter></ac:structured-macro></p>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'view-file attachment filename survives' $md 'Fw_ Current pricing rules.eml'
Assert-Contains 'attachment with spaces uses angle-bracket target' $md '(<Fw_ Current pricing rules.eml>)'

# Real filenames contain brackets, which would otherwise break the link text.
$s = '<ac:structured-macro ac:name="view-file"><ac:parameter ac:name="name"><ri:attachment ri:filename="[EXTERNAL] Patagonia Active Pricing Parameter Reco.pdf" /></ac:parameter></ac:structured-macro>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'brackets in filename are escaped in link text' $md '\[EXTERNAL\] Patagonia Active Pricing Parameter Reco.pdf'

# Two attachments in one paragraph must both come through.
$s = '<p><ac:structured-macro ac:name="view-file"><ac:parameter ac:name="name"><ri:attachment ri:filename="a.pdf" /></ac:parameter></ac:structured-macro><ac:structured-macro ac:name="view-file"><ac:parameter ac:name="name"><ri:attachment ri:filename="b.eml" /></ac:parameter></ac:structured-macro></p>'
$md = Convert-StorageToMarkdown $s
Assert-Contains 'first of two attachments survives' $md 'a.pdf'
Assert-Contains 'second of two attachments survives' $md 'b.eml'
Assert-Contains 'adjacent attachments are not run together' $md "](a.pdf)  `n["

# <br> must survive as a markdown hard break, not be flattened.
$s = '<p>Line one<br />Line two</p>'
Assert-Contains 'br becomes a markdown hard break' (Convert-StorageToMarkdown $s) "Line one  `nLine two"

# ac:link pointing at an attachment keeps a real target.
$s = '<p><ac:link><ri:attachment ri:filename="spec.xlsx" /><ac:plain-text-link-body><![CDATA[The spreadsheet]]></ac:plain-text-link-body></ac:link></p>'
Assert-Contains 'attachment link keeps text and filename' (Convert-StorageToMarkdown $s) '[The spreadsheet](spec.xlsx)'

# ac:link pointing at an external URL keeps the URL.
$s = '<p><ac:link><ri:url ri:value="https://example.com/x" /><ac:link-body>External</ac:link-body></ac:link></p>'
Assert-Contains 'url link keeps its target' (Convert-StorageToMarkdown $s) '[External](https://example.com/x)'

# Internal page links still degrade to plain text - there is no URL in storage.
$s = '<p>See <ac:link><ri:page ri:content-title="PBI 222127 - Tech Spec" /></ac:link> first.</p>'
Assert-Contains 'internal page link keeps its title as text' (Convert-StorageToMarkdown $s) 'PBI 222127 - Tech Spec'

# Confluence stores some emoji fallbacks as the literal text "\uXXXX", which must
# be decoded rather than written into the markdown verbatim.
$s = '<h2><ac:emoticon ac:name="calendar" ac:emoji-id="1f5d3" ac:emoji-fallback="\uD83D\uDDD3" /> Date</h2>'
$md = Convert-StorageToMarkdown $s
Assert-NotContains 'literal unicode escape is not emitted' $md '\u'
Assert-Contains 'heading text after the emoji survives' $md 'Date'
$emoji = [regex]::Match($md, '##\s*(.)').Groups[1].Value
$script:runs++
if ([char]::IsHighSurrogate($emoji[0])) { Write-Host '  PASS  emoji escape decodes to a real character' }
else { $script:fails++; Write-Host "  FAIL  emoji escape decodes to a real character (got U+{0:X4})" -f [int]$emoji[0] }

# A fallback that is already a real character must pass through untouched.
$s = '<p><ac:emoticon ac:emoji-fallback="ok" /> done</p>'
Assert-Contains 'plain fallback passes through' (Convert-StorageToMarkdown $s) 'ok done'

# A code macro inside a table cell must not split the row. CDATA is parked
# before parsing, so restoring it too late reintroduces newlines after the cell
# has been flattened.
$s = '<table><tbody><tr><th><p>Table</p></th><th><p>SQL</p></th></tr><tr><td><p>patTroveOrder</p></td><td><ac:structured-macro ac:name="code"><ac:parameter ac:name="language">sql</ac:parameter><ac:plain-text-body><![CDATA[with T as (
  select 1
)
select * from T;]]></ac:plain-text-body></ac:structured-macro></td></tr></tbody></table>'
$md = Convert-StorageToMarkdown $s
$rows = @($md -split "`n" | Where-Object { $_ -match '^\s*\|' })
$script:runs++
$colCounts = @($rows | ForEach-Object { ([regex]::Matches($_, '(?<!\\)\|')).Count } | Sort-Object -Unique)
if ($colCounts.Count -eq 1) { Write-Host '  PASS  code in a table cell keeps the table well-formed' }
else { $script:fails++; Write-Host ("  FAIL  code in a table cell keeps the table well-formed (col counts: {0})" -f ($colCounts -join ',')) }
Assert-Contains 'code content survives inside the cell' $md 'select * from T;'
Assert-NotContains 'no stray cdata token leaks out' $md '@@CNVCDATA'

Write-Host ''
Write-Host 'Markdown -> storage'

$mdIn = @'
## Heading

Text with `inline <code>` and **bold**.

```sql
SELECT 1 WHERE x > 2;
```

![Diagram](architecture.png)

| A | B |
| --- | --- |
| one | two |
'@
$html = Convert-MarkdownToStorage $mdIn '' $false
Assert-Contains 'code fence becomes code macro' $html 'ac:name="code"'
Assert-Contains 'code fence language is preserved' $html '<ac:parameter ac:name="language">sql</ac:parameter>'
Assert-Contains 'code body is CDATA wrapped' $html '<![CDATA[SELECT 1 WHERE x > 2;]]>'
Assert-Contains 'image becomes an attachment reference' $html '<ri:attachment ri:filename="architecture.png" />'
Assert-NotContains 'image markdown is not left as literal text' $html '![Diagram]'
Assert-Contains 'inline code angle brackets are re-escaped' $html '<code>inline &lt;code&gt;</code>'
Assert-Contains 'table header cell' $html '<th><p><strong>A</strong></p></th>'

# Markdown allows wrapped list items to continue on indented lines or on the
# next unindented line. Both must remain in the same <li><p> instead of becoming
# separate paragraphs and one-item lists.
$mdIn = @'
- First sentence wraps onto
  an indented continuation line.
- Second sentence uses
a lazy continuation line.
- Third item stays separate.
'@
$html = Convert-MarkdownToStorage $mdIn '' $false
Assert-Contains 'indented list continuation stays in item' $html '<li><p>First sentence wraps onto an indented continuation line.</p></li>'
Assert-Contains 'lazy list continuation stays in item' $html '<li><p>Second sentence uses a lazy continuation line.</p></li>'
Assert-Equal 'wrapped list produces one unordered list' ([string]([regex]::Matches($html, '<ul>').Count)) '1'
Assert-NotContains 'list continuation does not become standalone paragraph' $html '</ul><p>'

# Well-formedness, with the ac/ri prefixes bound as upload-page expects.
$wrapped = '<root xmlns:ac="http://atlassian.com/content" xmlns:ri="http://atlassian.com/resource/identifier">' + $html + '</root>'
$parsed = Select-Xml -Content $wrapped -XPath '//*' -ErrorAction SilentlyContinue -ErrorVariable xmlErr
$script:runs++
if ($xmlErr -or -not $parsed) { $script:fails++; Write-Host '  FAIL  generated storage is well-formed XML' }
else { Write-Host '  PASS  generated storage is well-formed XML' }

Write-Host ''
Write-Host 'Round trip (storage -> markdown -> storage)'

$orig = '<h2>Spec</h2><p>Lead in.</p><ac:structured-macro ac:name="code" ac:schema-version="1"><ac:parameter ac:name="language">sql</ac:parameter><ac:plain-text-body><![CDATA[SELECT a FROM b WHERE c > 1;]]></ac:plain-text-body></ac:structured-macro><ul><li><p>Alpha</p><ul><li><p>Beta</p></li></ul></li></ul><table><tbody><tr><th><p>K</p></th><th><p>V</p></th></tr><tr><td><p>x</p></td><td><p>y</p></td></tr></tbody></table><ac:image><ri:attachment ri:filename="flow.png" /></ac:image>'
$round = Convert-MarkdownToStorage (Convert-StorageToMarkdown $orig) '' $false
Assert-Contains 'round trip keeps the code macro' $round 'ac:name="code"'
Assert-Contains 'round trip keeps the code body' $round 'SELECT a FROM b WHERE c > 1;'
Assert-Contains 'round trip keeps the code language' $round '<ac:parameter ac:name="language">sql</ac:parameter>'
Assert-Contains 'round trip keeps the image' $round 'ri:filename="flow.png"'
Assert-Contains 'round trip keeps the heading' $round '<h2>Spec</h2>'
Assert-Contains 'round trip keeps the table' $round '<table'
Assert-Contains 'round trip keeps the nested list' $round '<ul><li><p>Alpha</p><ul><li><p>Beta</p></li></ul></li></ul>'

Write-Host ''
if ($script:fails -gt 0) {
    Write-Host "FAILED: $($script:fails) of $($script:runs) assertions"
    exit 1
}
Write-Host "All $($script:runs) assertions passed"
