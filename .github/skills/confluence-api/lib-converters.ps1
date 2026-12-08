# Shared Confluence storage-format converters, both directions.
# Dot-source this file to use them in any script:
#   . (Join-Path $PSScriptRoot 'lib-converters.ps1')                      # from confluence-api/
#   . (Join-Path $PSScriptRoot '..\confluence-api\lib-converters.ps1')    # from ado-cli/
#
#   Convert-StorageToMarkdown   storage XHTML -> markdown   (for fetching pages)
#   Convert-MarkdownToStorage   markdown -> storage XHTML   (for uploading pages)

# ---------------------------------------------------------------------------
# Convert-StorageToMarkdown
#
# Storage format is XML, so it is parsed into a DOM and walked node by node.
# It is deliberately NOT processed with a chain of regexes: that approach
# destroyed content silently. A self-closing macro such as
# <ac:structured-macro ac:name="toc" ... /> matches the opening half of a
# '<ac:structured-macro[^>]*>.*?</ac:structured-macro>' drop pattern, so the
# lazy tail ran on to the NEXT macro's closing tag and deleted every heading,
# paragraph and code block in between. A TOC macro at the top of a page was
# enough to swallow most of the page.
#
# Handled: headings, paragraphs, tables (incl. pipes in cells), nested lists,
# task lists, code/noformat macros (CDATA body + language), info/note/warning/
# tip/panel/expand macros, status lozenges, images (filename preserved), links,
# ADF extension panels, layout containers, and any unknown macro carrying a
# rich-text-body (its content is recursed into rather than dropped).
# ---------------------------------------------------------------------------

$script:CnvNsAc = 'http://atlassian.com/content'
$script:CnvNsRi = 'http://atlassian.com/resource/identifier'
$script:CnvNsAt = 'http://atlassian.com/template'

# Elements whose own markup carries no meaning - just emit their children.
$script:CnvTransparent = @(
    'layout', 'layout-section', 'layout-cell', 'span', 'div', 'section',
    'article', 'header', 'footer', 'main', 'nav', 'font', 'tt', 'small',
    'inline-comment-marker', 'adf-content', 'adf-mark', 'adf-mark-fragment',
    'rich-text-body', 'caption', 'cnvroot'
)

# Elements that are metadata only - emit nothing.
$script:CnvDropped = @(
    'adf-fallback', 'placeholder', 'parameter', 'adf-attribute',
    'task-id', 'task-status', 'colgroup', 'col'
)

function Reset-CnvLoss {
    $script:CnvLoss = @{}
}

function Add-CnvLoss([string]$kind) {
    if ($null -eq $script:CnvLoss) { $script:CnvLoss = @{} }
    if ($script:CnvLoss.ContainsKey($kind)) { $script:CnvLoss[$kind] = $script:CnvLoss[$kind] + 1 }
    else { $script:CnvLoss[$kind] = 1 }
}

# Returns the things in the page that markdown cannot represent, so a caller
# can warn before anyone re-uploads the fetched file.
function Get-CnvLossReport {
    if ($null -eq $script:CnvLoss) { return @() }
    $out = @()
    foreach ($k in ($script:CnvLoss.Keys | Sort-Object)) { $out += "$k x$($script:CnvLoss[$k])" }
    return $out
}

function Get-CnvAttr($el, [string]$name) {
    if ($null -eq $el) { return '' }
    if ($el.NodeType -ne [System.Xml.XmlNodeType]::Element) { return '' }
    $v = $el.GetAttribute($name)
    if ($v) { return $v }
    foreach ($ns in @($script:CnvNsAc, $script:CnvNsRi, $script:CnvNsAt)) {
        $v = $el.GetAttribute($name, $ns)
        if ($v) { return $v }
    }
    return ''
}

function Get-CnvMacroParam($el, [string]$name) {
    foreach ($c in $el.ChildNodes) {
        if ($c.NodeType -eq [System.Xml.XmlNodeType]::Element -and $c.LocalName -eq 'parameter') {
            if ((Get-CnvAttr $c 'name') -eq $name) { return $c.InnerText.Trim() }
        }
    }
    return ''
}

# Confluence sometimes stores an emoji fallback as the literal text "\uD83D\uDDD3"
# rather than the character, which would otherwise land in the markdown verbatim.
function ConvertFrom-CnvUnicodeEscape([string]$s) {
    if ($s -notmatch '\\u[0-9A-Fa-f]{4}') { return $s }
    return [regex]::Replace($s, '\\u([0-9A-Fa-f]{4})', {
        param($m)
        return [string][char][Convert]::ToInt32($m.Groups[1].Value, 16)
    })
}

function Get-CnvChildByName($el, [string]$localName) {
    foreach ($c in $el.ChildNodes) {
        if ($c.NodeType -eq [System.Xml.XmlNodeType]::Element -and $c.LocalName -eq $localName) { return $c }
    }
    return $null
}

# Attachment filenames can sit several levels down - the view-file macro nests
# <ri:attachment> inside an <ac:parameter>, where InnerText is empty.
function Get-CnvAttachmentName($el) {
    foreach ($c in $el.ChildNodes) {
        if ($c.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($c.LocalName -eq 'attachment') {
            $fn = Get-CnvAttr $c 'filename'
            if ($fn) { return $fn }
        }
        $deep = Get-CnvAttachmentName $c
        if ($deep) { return $deep }
    }
    return ''
}

# Filenames routinely contain spaces and brackets, both of which break a bare
# markdown link.
function Format-CnvLinkTo([string]$text, [string]$target) {
    if (-not $text) { $text = $target }
    $t = $text.Replace('[', '\[').Replace(']', '\]')
    if ($target -match '[ ()]') { $target = '<' + $target + '>' }
    return "[$t]($target)"
}

# A fence long enough that it cannot be closed early by backticks in the code.
function Get-CnvFence([string]$code) {
    $max = 0
    foreach ($m in [regex]::Matches($code, '`+')) { if ($m.Length -gt $max) { $max = $m.Length } }
    $n = 3
    if ($max -ge 3) { $n = $max + 1 }
    return ('`' * $n)
}

function Format-CnvCode([string]$code, [string]$lang) {
    $code = $code -replace "`r`n", "`n"
    $code = $code.Trim("`n")
    $fence = Get-CnvFence $code
    return "`n`n$fence$lang`n$code`n$fence`n`n"
}

function Format-CnvQuote([string]$text, [string]$label) {
    $text = ($text -replace "`r`n", "`n").Trim()
    if (-not $text -and -not $label) { return '' }
    $lines = $text -split "`n"
    $out = @()
    foreach ($l in $lines) {
        $t = $l.Trim()
        if ($t) { $out += "> $t" } else { $out += '>' }
    }
    $body = ($out -join "`n")
    if ($label) { $body = "> **$label**`n>`n" + $body }
    return "`n`n$body`n`n"
}

# CDATA bodies are parked before parsing so the XML reader cannot rewrite them.
# They must be put back as soon as the text is read, not at the very end - a code
# macro inside a table cell would otherwise reintroduce newlines after the cell
# had already been flattened, splitting the row and breaking the table.
function Restore-CnvCdata([string]$s) {
    if ($null -eq $s) { return '' }
    if ($s -notmatch '@@CNVCDATA\d+@@') { return $s }
    for ($i = 0; $i -lt $script:CnvCdataList.Count; $i++) {
        $raw = [string]$script:CnvCdataList[$i]
        $inner = $raw.Substring(9, $raw.Length - 12)
        $s = $s.Replace("@@CNVCDATA${i}@@", $inner)
    }
    return $s
}

# Collapses rendered markdown down to something that fits in one table cell.
function Format-CnvCell([string]$text) {
    $text = ($text -replace "`r`n", "`n").Trim()
    # A fenced block cannot exist inside a markdown table cell. Keep the code but
    # render it as <br />-separated lines so the row stays intact.
    $text = [regex]::Replace($text, '(?s)```[A-Za-z0-9_+#.-]*\n(.*?)\n?```', {
        param($m)
        $codeLines = @($m.Groups[1].Value.Trim() -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        return ($codeLines -join '<br />')
    })
    $text = [regex]::Replace($text, '\n{2,}', '<br />')
    $text = $text -replace "`n", ' '
    $text = [regex]::Replace($text, '\s{2,}', ' ')
    $text = $text.Replace('|', '\|')
    return $text.Trim()
}

function ConvertFrom-CnvChildren($node, [int]$depth) {
    $s = ''
    foreach ($c in $node.ChildNodes) { $s += ConvertFrom-CnvNode $c $depth }
    return $s
}

function ConvertFrom-CnvList($el, [int]$depth) {
    $ordered = ($el.LocalName -eq 'ol')
    $pad = ' ' * (2 * $depth)
    $n = 1
    $out = "`n"
    foreach ($li in $el.ChildNodes) {
        if ($li.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($li.LocalName -ne 'li') { continue }
        $inline = ''
        $nested = ''
        foreach ($c in $li.ChildNodes) {
            if ($c.NodeType -eq [System.Xml.XmlNodeType]::Element -and ($c.LocalName -eq 'ul' -or $c.LocalName -eq 'ol')) {
                $nested += ConvertFrom-CnvList $c ($depth + 1)
            }
            else { $inline += ConvertFrom-CnvNode $c $depth }
        }
        # A fenced block inside a list item must keep its line breaks.
        if ($inline -notmatch '```') {
            $inline = ($inline -replace "`r?`n", ' ')
            $inline = [regex]::Replace($inline, '\s{2,}', ' ')
        }
        else {
            $inline = [regex]::Replace($inline.Trim(), '\n{3,}', "`n`n")
        }
        $inline = $inline.Trim()
        $marker = '-'
        if ($ordered) { $marker = "$n." }
        if ($inline -or -not $nested) { $out += "`n$pad$marker $inline" }
        if ($nested) { $out += ("`n" + $nested.Trim("`n")) }
        $n++
    }
    return $out + "`n"
}

function ConvertFrom-CnvTaskList($el, [int]$depth) {
    $out = "`n"
    foreach ($task in $el.ChildNodes) {
        if ($task.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($task.LocalName -ne 'task') { continue }
        $statusNode = Get-CnvChildByName $task 'task-status'
        $box = '[ ]'
        if ($null -ne $statusNode -and $statusNode.InnerText.Trim() -eq 'complete') { $box = '[x]' }
        $bodyNode = Get-CnvChildByName $task 'task-body'
        $body = ''
        if ($null -ne $bodyNode) { $body = ConvertFrom-CnvChildren $bodyNode $depth }
        $body = ($body -replace "`r?`n", ' ')
        $body = [regex]::Replace($body, '\s{2,}', ' ').Trim()
        $out += "`n- $box $body"
    }
    return $out + "`n"
}

function ConvertFrom-CnvTable($el, [int]$depth) {
    $rows = New-Object System.Collections.ArrayList
    Add-CnvTableRows $el $rows $depth
    if ($rows.Count -eq 0) { return '' }
    $width = 0
    foreach ($r in $rows) { if ($r.Cells.Count -gt $width) { $width = $r.Cells.Count } }
    if ($width -eq 0) { return '' }

    $lines = New-Object System.Collections.ArrayList
    $headerDone = $false
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $cells = @($rows[$i].Cells)
        while ($cells.Count -lt $width) { $cells += '' }
        if (-not $headerDone) {
            # Confluence tables usually open with a th row; if this one does not,
            # the first row is still promoted, because a markdown table has to
            # have a header for the rest of the rows to render at all.
            [void]$lines.Add('| ' + (($cells | ForEach-Object { $_ }) -join ' | ') + ' |')
            $sep = @()
            for ($c = 0; $c -lt $width; $c++) { $sep += '---' }
            [void]$lines.Add('| ' + ($sep -join ' | ') + ' |')
            $headerDone = $true
        }
        else {
            [void]$lines.Add('| ' + ($cells -join ' | ') + ' |')
        }
    }
    return "`n`n" + ($lines -join "`n") + "`n`n"
}

# Walks to the tr elements without descending into a nested table.
function Add-CnvTableRows($node, $rows, [int]$depth) {
    foreach ($c in $node.ChildNodes) {
        if ($c.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($c.LocalName -eq 'table') { continue }
        if ($c.LocalName -eq 'tr') {
            $cells = New-Object System.Collections.ArrayList
            $isHeader = $true
            foreach ($cell in $c.ChildNodes) {
                if ($cell.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
                if ($cell.LocalName -ne 'th' -and $cell.LocalName -ne 'td') { continue }
                if ($cell.LocalName -eq 'td') { $isHeader = $false }
                $text = Format-CnvCell (ConvertFrom-CnvChildren $cell $depth)
                if ($cell.LocalName -eq 'th' -and $text) {
                    $text = $text -replace '^\*\*(.*)\*\*$', '$1'
                    if ($text) { $text = "**$text**" }
                }
                $span = Get-CnvAttr $cell 'colspan'
                [void]$cells.Add($text)
                if ($span -and [int]$span -gt 1) {
                    for ($s = 1; $s -lt [int]$span; $s++) { [void]$cells.Add('') }
                }
            }
            [void]$rows.Add([pscustomobject]@{ Cells = $cells; IsHeader = $isHeader })
        }
        else { Add-CnvTableRows $c $rows $depth }
    }
}

function ConvertFrom-CnvImage($el) {
    $target = ''
    $att = Get-CnvChildByName $el 'attachment'
    if ($null -ne $att) { $target = Get-CnvAttr $att 'filename' }
    if (-not $target) {
        $url = Get-CnvChildByName $el 'url'
        if ($null -ne $url) { $target = Get-CnvAttr $url 'value' }
    }
    $alt = Get-CnvAttr $el 'alt'
    $cap = Get-CnvChildByName $el 'caption'
    if ($null -ne $cap) {
        $capText = (ConvertFrom-CnvChildren $cap 0)
        $capText = ($capText -replace "`r?`n", ' ').Trim()
        if ($capText) { $alt = $capText }
    }
    if (-not $target) { Add-CnvLoss 'image (no filename)'; return '[image]' }
    Add-CnvLoss 'image'
    return "![$alt]($target)"
}

function ConvertFrom-CnvLink($el, [int]$depth) {
    $text = ''
    $body = Get-CnvChildByName $el 'link-body'
    if ($null -eq $body) { $body = Get-CnvChildByName $el 'plain-text-link-body' }
    if ($null -ne $body) { $text = (ConvertFrom-CnvChildren $body $depth).Trim() }

    $target = ''
    $page = Get-CnvChildByName $el 'page'
    if ($null -ne $page) { $target = Get-CnvAttr $page 'content-title' }

    # An attachment or external URL link has a real target worth keeping.
    $att = Get-CnvChildByName $el 'attachment'
    if ($null -ne $att) {
        $fn = Get-CnvAttr $att 'filename'
        if ($fn) {
            Add-CnvLoss 'attachment link'
            return (Format-CnvLinkTo $text $fn)
        }
    }
    $url = Get-CnvChildByName $el 'url'
    if ($null -ne $url) {
        $u = Get-CnvAttr $url 'value'
        if ($u) { return (Format-CnvLinkTo $text $u) }
    }

    if (-not $target) {
        $user = Get-CnvChildByName $el 'user'
        if ($null -ne $user) { $target = 'user' }
    }
    if (-not $text) { $text = $target }
    if (-not $text) { return '' }
    # Internal page links have no resolvable URL in storage format, so the link
    # text is kept as plain text rather than inventing a broken target.
    Add-CnvLoss 'internal link (rendered as text)'
    return $text
}

function ConvertFrom-CnvMacro($el, [int]$depth) {
    $name = Get-CnvAttr $el 'name'
    if (-not $name) { $name = '' }
    $lower = $name.ToLower()

    if ($lower -eq 'code' -or $lower -eq 'noformat' -or $lower -eq 'sql') {
        $bodyNode = Get-CnvChildByName $el 'plain-text-body'
        $code = ''
        if ($null -ne $bodyNode) { $code = Restore-CnvCdata $bodyNode.InnerText }
        $lang = Get-CnvMacroParam $el 'language'
        if ($lower -eq 'noformat') { $lang = '' }
        Add-CnvLoss 'code macro'
        return Format-CnvCode $code $lang
    }

    if ($lower -eq 'toc') { return '' }

    # Attached file cards. The filename is the only recoverable reference, so it
    # is emitted as a link the same way images are - if the attachments are ever
    # downloaded beside the markdown, these resolve.
    if (@('view-file', 'viewpdf', 'viewdoc', 'viewxls', 'viewppt', 'multimedia') -contains $lower) {
        $fn = Get-CnvAttachmentName $el
        if (-not $fn) { $fn = Get-CnvMacroParam $el 'name' }
        if (-not $fn) { Add-CnvLoss 'file attachment (no filename)'; return '' }
        Add-CnvLoss 'file attachment'
        # Attached files are block-level cards in Confluence, so each gets its
        # own line rather than being run together with the next one.
        return (Format-CnvLinkTo $fn $fn) + "  `n"
    }

    if (@('anchor', 'children', 'pagetree', 'profile-picture', 'excerpt-include', 'recently-updated', 'contributors') -contains $lower) {
        return ''
    }

    if ($lower -eq 'status') {
        $title = Get-CnvMacroParam $el 'title'
        if (-not $title) { return '' }
        Add-CnvLoss 'status lozenge'
        return '`' + $title + '`'
    }

    if ($lower -eq 'jira') {
        $key = Get-CnvMacroParam $el 'key'
        if ($key) { return $key }
        return ''
    }

    $rich = Get-CnvChildByName $el 'rich-text-body'

    if ($lower -eq 'expand') {
        $title = Get-CnvMacroParam $el 'title'
        if (-not $title) { $title = 'Expand' }
        $inner = ''
        if ($null -ne $rich) { $inner = ConvertFrom-CnvChildren $rich $depth }
        Add-CnvLoss 'expand macro'
        return "`n`n**$title**`n" + $inner.TrimEnd() + "`n`n"
    }

    $labels = @{
        'info' = 'Info'; 'note' = 'Note'; 'warning' = 'Warning'; 'tip' = 'Tip';
        'panel' = 'Panel'; 'success' = 'Success'; 'error' = 'Error'; 'caution' = 'Caution'
    }
    if ($labels.ContainsKey($lower)) {
        $inner = ''
        if ($null -ne $rich) { $inner = ConvertFrom-CnvChildren $rich $depth }
        $label = $labels[$lower]
        if ($lower -eq 'panel') {
            $t = Get-CnvMacroParam $el 'title'
            if ($t) { $label = $t }
        }
        Add-CnvLoss "$lower panel"
        return Format-CnvQuote $inner $label
    }

    # Unknown macro: never drop a body that has content in it.
    if ($null -ne $rich) {
        Add-CnvLoss "macro '$name'"
        return ConvertFrom-CnvChildren $rich $depth
    }
    $plain = Get-CnvChildByName $el 'plain-text-body'
    if ($null -ne $plain) {
        Add-CnvLoss "macro '$name'"
        return Format-CnvCode (Restore-CnvCdata $plain.InnerText) ''
    }
    if ($name) { Add-CnvLoss "macro '$name' (no body)" }
    return ''
}

function ConvertFrom-CnvAdfNode($el, [int]$depth) {
    $type = (Get-CnvAttr $el 'type').ToLower()
    $content = Get-CnvChildByName $el 'adf-content'
    $inner = ''
    if ($null -ne $content) { $inner = ConvertFrom-CnvChildren $content $depth }
    else { $inner = ConvertFrom-CnvChildren $el $depth }

    if ($type -eq 'panel') {
        $kind = ''
        foreach ($c in $el.ChildNodes) {
            if ($c.NodeType -eq [System.Xml.XmlNodeType]::Element -and $c.LocalName -eq 'adf-attribute') {
                if ((Get-CnvAttr $c 'key') -eq 'panel-type') { $kind = $c.InnerText.Trim() }
            }
        }
        if (-not $kind) { $kind = 'Panel' }
        $kind = $kind.Substring(0, 1).ToUpper() + $kind.Substring(1)
        Add-CnvLoss 'adf panel'
        return Format-CnvQuote $inner $kind
    }
    if ($type -eq 'expand') {
        $title = 'Expand'
        foreach ($c in $el.ChildNodes) {
            if ($c.NodeType -eq [System.Xml.XmlNodeType]::Element -and $c.LocalName -eq 'adf-attribute') {
                if ((Get-CnvAttr $c 'key') -eq 'title') { $title = $c.InnerText.Trim() }
            }
        }
        Add-CnvLoss 'adf expand'
        return "`n`n**$title**`n" + $inner.TrimEnd() + "`n`n"
    }
    return $inner
}

function ConvertFrom-CnvNode($n, [int]$depth) {
    $type = $n.NodeType
    if ($type -eq [System.Xml.XmlNodeType]::Text) {
        # Storage format indents its markup, so raw newlines inside text are
        # layout, not content.
        return ($n.Value -replace "`r?`n", ' ')
    }
    if ($type -eq [System.Xml.XmlNodeType]::CDATA) { return (Restore-CnvCdata $n.Value) }
    # With PreserveWhitespace on, inline spacing arrives as its own node. A run
    # containing a newline is markup indentation; one without is a real space
    # between two inline elements and must be kept.
    if ($type -eq [System.Xml.XmlNodeType]::Whitespace -or $type -eq [System.Xml.XmlNodeType]::SignificantWhitespace) {
        if ($n.Value -match "`n") { return '' }
        return ' '
    }
    if ($type -ne [System.Xml.XmlNodeType]::Element) { return '' }

    $name = $n.LocalName

    if ($script:CnvDropped -contains $name) { return '' }
    if ($script:CnvTransparent -contains $name) { return ConvertFrom-CnvChildren $n $depth }

    switch ($name) {
        'structured-macro' { return ConvertFrom-CnvMacro $n $depth }
        'adf-extension'    { return ConvertFrom-CnvChildren $n $depth }
        'adf-node'         { return ConvertFrom-CnvAdfNode $n $depth }
        'image'            { return ConvertFrom-CnvImage $n }
        'link'             { return ConvertFrom-CnvLink $n $depth }
        'task-list'        { return ConvertFrom-CnvTaskList $n $depth }
        'table'            { return ConvertFrom-CnvTable $n $depth }
        'ul'               { return ConvertFrom-CnvList $n $depth }
        'ol'               { return ConvertFrom-CnvList $n $depth }
        'emoticon' {
            $fb = Get-CnvAttr $n 'emoji-fallback'
            if (-not $fb) { $fb = Get-CnvAttr $n 'emoji-shortname' }
            if ($fb) { return (ConvertFrom-CnvUnicodeEscape $fb) }
            return ''
        }
        'time' {
            $dt = Get-CnvAttr $n 'datetime'
            if ($dt) { return $dt }
            return ''
        }
        'br'   { return "  `n" }
        'hr'   { return "`n`n---`n`n" }
        'p'    { return "`n`n" + (ConvertFrom-CnvChildren $n $depth).Trim() + "`n`n" }
        'blockquote' { return Format-CnvQuote (ConvertFrom-CnvChildren $n $depth) '' }
        'pre'  { return Format-CnvCode (Restore-CnvCdata $n.InnerText) '' }
        'code' { return '`' + ((ConvertFrom-CnvChildren $n $depth) -replace "`r?`n", ' ') + '`' }
        'strong' { return Format-CnvEmphasis (ConvertFrom-CnvChildren $n $depth) '**' }
        'b'      { return Format-CnvEmphasis (ConvertFrom-CnvChildren $n $depth) '**' }
        'em'     { return Format-CnvEmphasis (ConvertFrom-CnvChildren $n $depth) '*' }
        'i'      { return Format-CnvEmphasis (ConvertFrom-CnvChildren $n $depth) '*' }
        'del'    { return Format-CnvEmphasis (ConvertFrom-CnvChildren $n $depth) '~~' }
        's'      { return Format-CnvEmphasis (ConvertFrom-CnvChildren $n $depth) '~~' }
        'strike' { return Format-CnvEmphasis (ConvertFrom-CnvChildren $n $depth) '~~' }
        'a' {
            $href = Get-CnvAttr $n 'href'
            $text = (ConvertFrom-CnvChildren $n $depth).Trim()
            if (-not $text) { $text = $href }
            if (-not $href) { return $text }
            return "[$text]($href)"
        }
    }

    if ($name -match '^h([1-6])$') {
        $level = [int]$matches[1]
        $text = (ConvertFrom-CnvChildren $n $depth)
        $text = ($text -replace "`r?`n", ' ')
        $text = [regex]::Replace($text, '\s{2,}', ' ').Trim()
        if (-not $text) { return '' }
        return "`n`n" + ('#' * $level) + " $text`n`n"
    }

    return ConvertFrom-CnvChildren $n $depth
}

# Emphasis markers must sit next to non-space characters or markdown ignores them.
function Format-CnvEmphasis([string]$text, [string]$marker) {
    if ($null -eq $text) { return '' }
    $trimmed = $text.Trim()
    if (-not $trimmed) { return $text }
    $lead = ''
    $trail = ''
    if ($text -match '^\s') { $lead = ' ' }
    if ($text -match '\s$') { $trail = ' ' }
    return "$lead$marker$trimmed$marker$trail"
}

# Storage format is XML, but it carries HTML named entities that XML does not
# define (&nbsp;, &rsquo;, ...). Those are decoded to literal characters first,
# while CDATA sections are held aside so code content is never rewritten.
function ConvertTo-CnvParsableXml([string]$s) {
    $cdata = New-Object System.Collections.ArrayList
    $s = [regex]::Replace($s, '<!\[CDATA\[.*?\]\]>', {
        param($m)
        $i = $cdata.Add($m.Value)
        return "<![CDATA[@@CNVCDATA${i}@@]]>"
    }, 'Singleline')

    $s = [regex]::Replace($s, '&([A-Za-z][A-Za-z0-9]{1,31});', {
        param($m)
        $nm = $m.Groups[1].Value
        if (@('amp', 'lt', 'gt', 'quot', 'apos') -contains $nm) { return $m.Value }
        $dec = [System.Net.WebUtility]::HtmlDecode($m.Value)
        if ($dec -eq $m.Value) { return '&amp;' + $nm + ';' }
        $dec = $dec.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
        return $dec
    })

    return [pscustomobject]@{ Xml = $s; Cdata = $cdata }
}

function Convert-StorageToMarkdown($html) {
    if (-not $html) { return '' }
    Reset-CnvLoss

    $prep = ConvertTo-CnvParsableXml ([string]$html)
    $script:CnvCdataList = $prep.Cdata
    $wrapped = '<cnvroot xmlns:ac="' + $script:CnvNsAc + '" xmlns:ri="' + $script:CnvNsRi + '" xmlns:at="' + $script:CnvNsAt + '">' + $prep.Xml + '</cnvroot>'

    # Select-Xml is a cmdlet, so it honours -ErrorAction; XmlDocument.LoadXml
    # would throw a terminating error that cannot be handled without try/catch.
    # It is used to validate only - the real load needs PreserveWhitespace, or
    # the single space in '<strong>Key:</strong> <code>val</code>' is discarded
    # as insignificant and the words run together.
    $check = Select-Xml -Content $wrapped -XPath '/cnvroot' -ErrorAction SilentlyContinue -ErrorVariable xmlErr
    if ($xmlErr -or -not $check) {
        Write-Host 'WARNING: storage body did not parse as XML; falling back to regex conversion (lower fidelity).'
        if ($xmlErr) { Write-Host "  $($xmlErr[0])" }
        Add-CnvLoss 'XML PARSE FAILED - output is degraded'
        return (Convert-CnvStorageToMarkdownFallback ([string]$html))
    }

    # Safe to load directly now that the content is known to parse.
    $doc = New-Object System.Xml.XmlDocument
    $doc.PreserveWhitespace = $true
    $doc.LoadXml($wrapped)

    $md = ConvertFrom-CnvNode $doc.DocumentElement 0

    # Safety net - any token not already resolved at the point it was read.
    $md = Restore-CnvCdata $md

    $md = $md -replace "`r`n", "`n"
    # Blank out whitespace-only lines, but leave trailing spaces after real text
    # alone - two of them are a markdown hard break, which is how <br> survives.
    $md = [regex]::Replace($md, '(?m)^[ \t]+$', '')
    $md = [regex]::Replace($md, '\n{3,}', "`n`n")
    return $md.Trim()
}

# Degraded path, used only when the body is not well-formed XML. It keeps the
# structure the regex chain can handle, but pulls code bodies out first and
# unwraps macros innermost-first so nothing is silently eaten.
function Convert-CnvStorageToMarkdownFallback($html) {
    $md = $html

    # Code macros -> fences, before anything can drop them.
    $md = [regex]::Replace($md, '<ac:structured-macro[^>]*ac:name="(?:code|noformat)".*?<!\[CDATA\[(.*?)\]\]>.*?</ac:structured-macro>', {
        param($m)
        "`n`n```````n" + $m.Groups[1].Value + "`n```````n`n"
    }, 'Singleline')

    # Self-closing macros first - these are what made the generic drop pattern
    # run away and delete the rest of the page.
    $md = [regex]::Replace($md, '<ac:structured-macro[^>]*/>', '')

    $md = [regex]::Replace($md, '<ac:layout[^>]*>|</ac:layout>|<ac:layout-section[^>]*>|</ac:layout-section>|<ac:layout-cell[^>]*>|</ac:layout-cell>', '', 'Singleline')
    $md = [regex]::Replace($md, '<ac:adf-fallback>.*?</ac:adf-fallback>', '', 'Singleline')

    # Unwrap macros innermost-first so a nested macro cannot truncate the match.
    for ($i = 0; $i -lt 25; $i++) {
        $before = $md
        $md = [regex]::Replace($md, '<ac:structured-macro(?:(?!<ac:structured-macro).)*?</ac:structured-macro>', {
            param($m)
            $v = $m.Value
            $rb = [regex]::Match($v, '<ac:rich-text-body>(.*?)</ac:rich-text-body>', 'Singleline')
            if ($rb.Success) { return "`n`n> " + $rb.Groups[1].Value + "`n`n" }
            $st = [regex]::Match($v, 'ac:name="status".*?ac:name="title">(.*?)</ac:parameter>', 'Singleline')
            if ($st.Success) { return '`' + $st.Groups[1].Value + '`' }
            return ''
        }, 'Singleline')
        if ($md -eq $before) { break }
    }

    $md = [regex]::Replace($md, '<ac:adf-extension>.*?<ac:adf-content>(.*?)</ac:adf-content>.*?</ac:adf-extension>', { "`n> $($args[0].Groups[1].Value)`n" }, 'Singleline')
    $md = [regex]::Replace($md, '<ac:link[^>]*>.*?<ac:link-body>(.*?)</ac:link-body>.*?</ac:link>', '$1', 'Singleline')
    $md = [regex]::Replace($md, '<ac:link[^>]*>\s*<ri:page[^>]*ri:content-title="([^"]*)"[^>]*/>\s*</ac:link>', '$1', 'Singleline')
    $md = [regex]::Replace($md, '<ac:link[^>]*/>', '')
    $md = [regex]::Replace($md, '<ac:image[^>]*>\s*<ri:attachment[^>]*ri:filename="([^"]*)"[^>]*/>.*?</ac:image>', '![]($1)', 'Singleline')
    $md = [regex]::Replace($md, '<ac:image[^>]*>.*?</ac:image>', '[image]', 'Singleline')
    $md = [regex]::Replace($md, '<ac:image[^>]*/>', '[image]', 'Singleline')

    $md = [regex]::Replace($md, '<strong[^>]*>(.*?)</strong>', '**$1**', 'Singleline')
    $md = [regex]::Replace($md, '<b[^>]*>(.*?)</b>',           '**$1**', 'Singleline')
    $md = [regex]::Replace($md, '<em[^>]*>(.*?)</em>',         '*$1*',   'Singleline')
    $md = [regex]::Replace($md, '<del[^>]*>(.*?)</del>',       '~~$1~~', 'Singleline')
    $md = [regex]::Replace($md, '<s[^>]*>(.*?)</s>',           '~~$1~~', 'Singleline')
    $md = [regex]::Replace($md, '<code[^>]*>(.*?)</code>',     '`$1`',   'Singleline')
    $md = [regex]::Replace($md, '<a\s[^>]*href="([^"]*)"[^>]*>(.*?)</a>', '[$2]($1)', 'Singleline')
    $md = [regex]::Replace($md, '<br\s*/?>', "  `n")

    $md = [regex]::Replace($md, '(<t[hd][^>]*>)(.*?)(</t[hd]>)', {
        $inner = [regex]::Replace($args[0].Groups[2].Value, '<p[^>]*>(.*?)</p>', '$1 ', 'Singleline')
        $inner = [regex]::Replace($inner, '<p[^>]*/>', '')
        $inner = [regex]::Replace($inner, '\r?\n', ' ')
        $inner = [regex]::Replace($inner, '\s{2,}', ' ')
        $inner = $inner.Replace('|', '\|')
        "$($args[0].Groups[1].Value)$($inner.Trim())$($args[0].Groups[3].Value)"
    }, 'Singleline')
    $md = [regex]::Replace($md, '(<li[^>]*>)(.*?)(</li>)', {
        $inner = [regex]::Replace($args[0].Groups[2].Value, '<p[^>]*>(.*?)</p>', '$1 ', 'Singleline')
        $inner = [regex]::Replace($inner, '<p[^>]*/>', '')
        "$($args[0].Groups[1].Value)$($inner.Trim())$($args[0].Groups[3].Value)"
    }, 'Singleline')

    $md = [regex]::Replace($md, '<th[^>]*>(.*?)</th>', { $c = $args[0].Groups[1].Value.Trim() -replace '^\*\*|\*\*$',''; "| **$c** " }, 'Singleline')
    $md = [regex]::Replace($md, '<td[^>]*>(.*?)</td>', { "| $($args[0].Groups[1].Value.Trim()) " }, 'Singleline')
    $md = [regex]::Replace($md, '<tr[^>]*>(\s*(\|\s*\*\*[^|]+\*\*\s*)+)\s*</tr>', {
        $cells = $args[0].Groups[1].Value.Trim()
        $sep = [regex]::Matches($cells, '\|') | ForEach-Object { '|---' }
        "`n$cells|`n$($sep -join '')|"
    }, 'Singleline')
    $md = [regex]::Replace($md, '<tr[^>]*>(.*?)</tr>', { "`n$($args[0].Groups[1].Value.Trim())|" }, 'Singleline')
    $md = [regex]::Replace($md, '<table[^>]*>|</table>|<t(?:body|head|foot)[^>]*>|</t(?:body|head|foot)>', '')

    $md = [regex]::Replace($md, '<li[^>]*>(.*?)</li>', { "`n- $($args[0].Groups[1].Value.Trim())" }, 'Singleline')
    $md = [regex]::Replace($md, '<ul[^>]*>|</ul>|<ol[^>]*>|</ol>', "`n")

    for ($h = 1; $h -le 6; $h++) {
        $md = [regex]::Replace($md, "<h$h[^>]*>(.*?)</h$h>", { "`n" + ('#' * $h) + " $($args[0].Groups[1].Value.Trim())`n" }, 'Singleline')
    }

    $md = [regex]::Replace($md, '<p[^>]*>(.*?)</p>', { "`n$($args[0].Groups[1].Value.Trim())`n" }, 'Singleline')
    $md = [regex]::Replace($md, '<p[^>]*/>', "`n")
    $md = [regex]::Replace($md, '<[^>]+>', '')

    $md = [System.Net.WebUtility]::HtmlDecode($md)
    $md = [regex]::Replace($md, '\n{3,}', "`n`n")
    return $md.Trim()
}

# ---------------------------------------------------------------------------
# Convert-MarkdownToStorage
#
# Converts markdown into Confluence storage-format XHTML, following the
# conventions Confluence itself emits: table cells wrap their content in <p>,
# header cells add <strong>, inline code uses <code> with escaped angle
# brackets, and blockquotes wrap their lines in <p>.
#
# local-id / ac:local-id attributes are deliberately omitted - Confluence
# regenerates them on save.
#
# Supported: h1-h6, paragraphs, tables, ordered/unordered lists (one level of
# nesting), blockquotes, fenced code blocks, inline code, bold, italic, links
# and horizontal rules. Images and raw HTML passthrough are NOT supported.
#
# Params:
#   $markdown    - the markdown text
#   $startMarker - optional regex; skip everything before the first line
#                  matching it. Use to drop a fetch preamble, e.g.
#                  '^##\s+Overview\s*$'. Omit to convert the whole document.
#   $includeToc  - $true to prepend the Confluence TOC macro.
# ---------------------------------------------------------------------------
function Convert-MarkdownToStorage($markdown, $startMarker = '', $includeToc = $false) {
    if (-not $markdown) { return '' }

    $lines = $markdown -split "`r?`n"

    $script:cnvCodes = New-Object System.Collections.ArrayList

    function ConvertTo-CnvEscaped([string]$s) {
        $s = $s.Replace('&', '&amp;')
        $s = $s.Replace('<', '&lt;')
        $s = $s.Replace('>', '&gt;')
        return $s
    }

    # Code spans are lifted out before anything else so their contents are never
    # treated as markup, then reinserted escaped. This is what keeps literal
    # angle brackets inside backticks intact.
    function ConvertTo-CnvInline([string]$t) {
        if ($null -eq $t) { return '' }

        $script:cnvCodes.Clear()
        $marker = [char]1

        $evaluator = {
            param($m)
            $i = $script:cnvCodes.Add($m.Groups[1].Value)
            return "$marker" + "CODE" + $i + "$marker"
        }
        $t = [regex]::Replace($t, '`([^`]+)`', $evaluator)

        $t = ConvertTo-CnvEscaped $t

        # Images before links - '![alt](src)' would otherwise match the link
        # pattern and leave a stray '!' behind.
        $t = [regex]::Replace($t, '!\[([^\]]*)\]\(([^)]+)\)', {
            param($m)
            $alt = $m.Groups[1].Value
            $src = $m.Groups[2].Value
            if ($src -match '^https?://') { $res = '<ri:url ri:value="' + $src + '" />' }
            else { $res = '<ri:attachment ri:filename="' + $src + '" />' }
            $altAttr = ''
            if ($alt) { $altAttr = ' ac:alt="' + $alt + '"' }
            return '<ac:image' + $altAttr + '>' + $res + '</ac:image>'
        })

        # Links before emphasis so link text can still be emphasised.
        $t = [regex]::Replace($t, '\[([^\]]+)\]\(([^)]+)\)', '<a href="$2">$1</a>')
        $t = [regex]::Replace($t, '\*\*([^*]+)\*\*', '<strong>$1</strong>')
        $t = [regex]::Replace($t, '~~([^~]+)~~', '<s>$1</s>')
        $t = [regex]::Replace($t, '(?<![\*\w])\*([^*\s][^*]*)\*(?!\*)', '<em>$1</em>')
        # Underscore emphasis. The word-boundary guards keep identifiers such as
        # WW_APPROVE or snake_case intact - only a leading underscore that does
        # not follow a word character can open emphasis.
        $t = [regex]::Replace($t, '(?<!\w)_([^_\n]+)_(?!\w)', '<em>$1</em>')

        for ($i = 0; $i -lt $script:cnvCodes.Count; $i++) {
            $esc = ConvertTo-CnvEscaped ([string]$script:cnvCodes[$i])
            $t = $t.Replace("$marker" + "CODE" + $i + "$marker", "<code>$esc</code>")
        }

        return $t
    }

    $sb = New-Object System.Text.StringBuilder
    if ($includeToc) {
        [void]$sb.Append('<ac:structured-macro ac:name="toc" ac:schema-version="1" data-layout="default"><ac:parameter ac:name="style">none</ac:parameter></ac:structured-macro>')
    }

    $para = New-Object System.Collections.ArrayList
    $quote = New-Object System.Collections.ArrayList
    $tableRows = New-Object System.Collections.ArrayList
    $listItems = New-Object System.Collections.ArrayList
    $codeBuf = New-Object System.Collections.ArrayList
    $listOrdered = $false
    $inCode = $false
    $codeLang = ''

    function Add-CnvPara {
        if ($para.Count -gt 0) {
            [void]$sb.Append('<p>' + (ConvertTo-CnvInline ($para -join ' ')) + '</p>')
            $para.Clear()
        }
    }

    function Add-CnvQuote {
        if ($quote.Count -gt 0) {
            [void]$sb.Append('<blockquote>')
            foreach ($q in $quote) { [void]$sb.Append('<p>' + (ConvertTo-CnvInline $q) + '</p>') }
            [void]$sb.Append('</blockquote>')
            $quote.Clear()
        }
    }

    function Add-CnvList {
        if ($listItems.Count -gt 0) {
            $tag = if ($listOrdered) { 'ol' } else { 'ul' }
            [void]$sb.Append("<$tag>")
            $openLi = $false
            $openNested = $false
            foreach ($item in $listItems) {
                $txt = ConvertTo-CnvInline $item.Text
                if ($item.Level -eq 0 -or -not $openLi) {
                    if ($openNested) { [void]$sb.Append('</ul>'); $openNested = $false }
                    if ($openLi) { [void]$sb.Append('</li>'); $openLi = $false }
                    # Left open so a following nested list is emitted inside this item.
                    [void]$sb.Append('<li><p>' + $txt + '</p>')
                    $openLi = $true
                }
                else {
                    if (-not $openNested) { [void]$sb.Append('<ul>'); $openNested = $true }
                    [void]$sb.Append('<li><p>' + $txt + '</p></li>')
                }
            }
            if ($openNested) { [void]$sb.Append('</ul>') }
            if ($openLi) { [void]$sb.Append('</li>') }
            [void]$sb.Append("</$tag>")
            $listItems.Clear()
        }
    }

    function Add-CnvTable {
        if ($tableRows.Count -gt 0) {
            [void]$sb.Append('<table data-layout="default"><tbody>')
            $first = $true
            foreach ($row in $tableRows) {
                [void]$sb.Append('<tr>')
                foreach ($cell in $row) {
                    $inner = ConvertTo-CnvInline $cell
                    if ($first) { [void]$sb.Append("<th><p><strong>$inner</strong></p></th>") }
                    else { [void]$sb.Append("<td><p>$inner</p></td>") }
                }
                [void]$sb.Append('</tr>')
                $first = $false
            }
            [void]$sb.Append('</tbody></table>')
            $tableRows.Clear()
        }
    }

    function Add-CnvAll { Add-CnvPara; Add-CnvQuote; Add-CnvList; Add-CnvTable }

    $start = 0
    if ($startMarker) {
        $found = $false
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match $startMarker) { $start = $i; $found = $true; break }
        }
        if (-not $found) {
            Write-Host "ERROR: start marker '$startMarker' not found in markdown"
            return ''
        }
    }

    for ($i = $start; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $trim = $line.Trim()

        # Fenced code blocks
        if ($trim -match '^[`]{3}') {
            if ($inCode) {
                $langParam = ''
                if ($codeLang) { $langParam = '<ac:parameter ac:name="language">' + $codeLang + '</ac:parameter>' }
                # A literal ']]>' inside the code would close the CDATA early.
                $codeText = ($codeBuf -join "`n").Replace(']]>', ']]]]><![CDATA[>')
                [void]$sb.Append('<ac:structured-macro ac:name="code" ac:schema-version="1">' + $langParam + '<ac:plain-text-body><![CDATA[' + $codeText + ']]></ac:plain-text-body></ac:structured-macro>')
                $codeBuf.Clear()
                $inCode = $false
                $codeLang = ''
            }
            else {
                Add-CnvAll
                $inCode = $true
                $codeLang = ''
                if ($trim -match '^[`]{3,}\s*([A-Za-z0-9_+#.-]+)\s*$') { $codeLang = $matches[1] }
            }
            continue
        }
        if ($inCode) { [void]$codeBuf.Add($line); continue }

        if ($trim -eq '') { Add-CnvAll; continue }

        # Horizontal rule - dropped; Confluence pages rarely use them
        if ($trim -match '^-{3,}$') { Add-CnvAll; continue }

        if ($trim -match '^(#{1,6})\s+(.*)$') {
            Add-CnvAll
            $level = $matches[1].Length
            [void]$sb.Append("<h$level>" + (ConvertTo-CnvInline $matches[2].Trim()) + "</h$level>")
            continue
        }

        if ($trim -match '^\|') {
            Add-CnvPara; Add-CnvQuote; Add-CnvList
            # separator row
            if ($trim -match '^\|[\s:\-\|]+\|$' -and $trim -match '\-\-') { continue }
            $cells = $trim.Trim('|') -split '(?<!\\)\|' | ForEach-Object { $_.Trim().Replace('\|', '|') }
            [void]$tableRows.Add(@($cells))
            continue
        }
        else { Add-CnvTable }

        if ($trim -match '^>\s?(.*)$') {
            Add-CnvPara; Add-CnvList
            [void]$quote.Add($matches[1].Trim())
            continue
        }
        else { Add-CnvQuote }

        if ($trim -match '^(\d+)\.\s+(.*)$') {
            Add-CnvPara
            if ($listItems.Count -gt 0 -and -not $listOrdered) { Add-CnvList }
            $listOrdered = $true
            $indent = $line.Length - $line.TrimStart().Length
            $lvl = if ($indent -ge 2) { 1 } else { 0 }
            [void]$listItems.Add([pscustomobject]@{ Level = $lvl; Text = $matches[2].Trim() })
            continue
        }

        if ($trim -match '^[-*]\s+(.*)$') {
            Add-CnvPara
            if ($listItems.Count -gt 0 -and $listOrdered) { Add-CnvList }
            $listOrdered = $false
            $indent = $line.Length - $line.TrimStart().Length
            $lvl = if ($indent -ge 2) { 1 } else { 0 }
            [void]$listItems.Add([pscustomobject]@{ Level = $lvl; Text = $matches[1].Trim() })
            continue
        }

        # A plain line after a list marker is a continuation of that item. This
        # supports both conventional indented wrapping and Markdown's lazy
        # continuation syntax. A blank line, heading, table, quote, code block, or
        # new list item flushes the list before normal parsing resumes.
        if ($listItems.Count -gt 0) {
            $lastItem = $listItems[$listItems.Count - 1]
            $lastItem.Text = $lastItem.Text + ' ' + $trim
            continue
        }

        [void]$para.Add($trim)
    }

    Add-CnvAll

    return $sb.ToString()
}
