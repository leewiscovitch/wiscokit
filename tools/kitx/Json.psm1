# JSON with comments and trailing commas (Windows Terminal's and VS Code's settings): its top-level members found by
# position, so a value is replaced or added and every other byte stays, comments included.
Set-StrictMode -Version Latest

function Get-KitJsonMember([string]$Text) {
    # The top-level object's members of a JSON text with comments: name, the value's first and last index.
    # Arrays at the top level are walked for their items too (Items: first and last index of each).
    $members = [Collections.Generic.List[object]]::new()
    $depth = 0; $i = 0; $n = $Text.Length
    $key = $null; $valStart = -1; $lastString = $null; $items = $null; $itemStart = -1; $open = -1
    $solid = -1   # the last character that is neither space nor comment: where a plain value ends
    while ($i -lt $n) {
        $ch = $Text[$i]
        if ($ch -eq '/' -and $i + 1 -lt $n -and $Text[$i + 1] -eq '/') { $j = $Text.IndexOf("`n", $i); $i = if ($j -lt 0) { $n } else { $j }; continue }
        if ($ch -eq '/' -and $i + 1 -lt $n -and $Text[$i + 1] -eq '*') { $j = $Text.IndexOf('*/', $i + 2); $i = if ($j -lt 0) { $n } else { $j + 2 }; continue }
        if ($ch -eq '"') {
            $s = $i; $i++
            while ($i -lt $n -and $Text[$i] -ne '"') { if ($Text[$i] -eq '\') { $i++ }; $i++ }
            $solid = $i
            if ($depth -eq 1 -and $null -eq $key) { $lastString = $Text.Substring($s + 1, $i - $s - 1) }
            if ($depth -eq 2 -and $null -ne $items -and $itemStart -lt 0) { $itemStart = $s }
            $i++; continue
        }
        if ($ch -eq ':' -and $depth -eq 1 -and $null -eq $key) {
            $key = $lastString; $j = $i + 1
            while ($j -lt $n -and [char]::IsWhiteSpace($Text[$j])) { $j++ }
            $valStart = $j; $i++; continue
        }
        if ($ch -eq '{' -or $ch -eq '[') {
            if ($depth -eq 1 -and $ch -eq '[') { $items = [Collections.Generic.List[object]]::new(); $open = $i }
            elseif ($depth -eq 2 -and $null -ne $items -and $itemStart -lt 0) { $itemStart = $i }
            $depth++; $i++; continue
        }
        if ($ch -eq '}' -or $ch -eq ']') {
            if ($depth -eq 2 -and $null -ne $items -and $itemStart -ge 0) {
                # A plain value as the list's last item: it ends before the `]`.
                $items.Add([pscustomobject]@{ First = $itemStart; Last = $solid }); $itemStart = -1
            }
            if ($depth -eq 1 -and $null -ne $key) {
                # A plain value as the object's last member: it ends before the `}`.
                $members.Add([pscustomobject]@{ Name = $key; First = $valStart; Last = $solid; Open = -1; Items = $null }); $key = $null
            }
            $depth--
            if ($depth -eq 2 -and $null -ne $items -and $itemStart -ge 0) { $items.Add([pscustomobject]@{ First = $itemStart; Last = $i }); $itemStart = -1 }
            if ($depth -eq 1 -and $null -ne $key) {
                $members.Add([pscustomobject]@{ Name = $key; First = $valStart; Last = $i; Open = $open; Items = $items })
                $key = $null; $items = $null; $open = -1
            }
            $solid = $i; $i++; continue
        }
        if ($ch -eq ',' -and $depth -eq 2 -and $null -ne $items -and $itemStart -ge 0) {
            $items.Add([pscustomobject]@{ First = $itemStart; Last = $solid }); $itemStart = -1
        }
        if ($ch -eq ',' -and $depth -eq 1 -and $null -ne $key) {
            $members.Add([pscustomobject]@{ Name = $key; First = $valStart; Last = $solid; Open = -1; Items = $null })
            $key = $null
        }
        if ($depth -eq 2 -and $null -ne $items -and $itemStart -lt 0 -and -not [char]::IsWhiteSpace($ch) -and $ch -ne ',') { $itemStart = $i }
        if (-not [char]::IsWhiteSpace($ch)) { $solid = $i }
        $i++
    }
    $members
}

function Get-KitIndent([string]$Text, [int]$At) {
    # The whitespace at the start of the line that holds index $At.
    $s = $Text.LastIndexOf("`n", [Math]::Max(0, $At - 1)) + 1
    $j = $s; while ($j -lt $Text.Length -and ($Text[$j] -eq ' ' -or $Text[$j] -eq "`t")) { $j++ }
    $Text.Substring($s, $j - $s)
}

function Get-KitJsonEnd([string]$Text) {
    # The index of the top-level object's closing brace: the last `}` outside strings and comments; -1 when none.
    $i = 0; $n = $Text.Length; $last = -1
    while ($i -lt $n) {
        $ch = $Text[$i]
        if ($ch -eq '/' -and $i + 1 -lt $n -and $Text[$i + 1] -eq '/') { $j = $Text.IndexOf("`n", $i); $i = if ($j -lt 0) { $n } else { $j }; continue }
        if ($ch -eq '/' -and $i + 1 -lt $n -and $Text[$i + 1] -eq '*') { $j = $Text.IndexOf('*/', $i + 2); $i = if ($j -lt 0) { $n } else { $j + 2 }; continue }
        if ($ch -eq '"') { $i++; while ($i -lt $n -and $Text[$i] -ne '"') { if ($Text[$i] -eq '\') { $i++ }; $i++ }; $i++; continue }
        if ($ch -eq '}') { $last = $i }
        $i++
    }
    $last
}

function ConvertTo-KitJsonValue($Value) {
    # One line of JSON for a value (a string, a number, a bool, a list, an object).
    ConvertTo-Json -InputObject $Value -Depth 20 -Compress
}

function Merge-KitJsonText {
    # $Text (a JSON object, comments and trailing commas allowed) with each of $Values' keys set: a member already
    # there gets the new value in its place, a missing one is added after the last member. Throws when $Text isn't
    # a JSON object; the result is parsed again before it is returned.
    param([AllowEmptyString()][string]$Text, [Parameter(Mandatory)][Collections.IDictionary]$Values)
    $nl = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    if ($Text.Trim() -eq '') { $Text = "{$nl}$nl" }
    try { $parsed = $Text | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { throw "it isn't JSON: $($_.Exception.Message.Split("`n")[0])" }
    if ($parsed -isnot [Collections.IDictionary]) { throw 'it is no JSON object' }
    foreach ($k in $Values.Keys) {
        $v = ConvertTo-KitJsonValue $Values[$k]
        $members = @(Get-KitJsonMember $Text)
        $same = @($members | Where-Object Name -CEQ $k)
        if ($same.Count -gt 0) {
            # Every member of that name (VS Code reads the last one), from the end so the positions stay right.
            for ($m = $same.Count - 1; $m -ge 0; $m--) {
                $Text = $Text.Remove($same[$m].First, $same[$m].Last - $same[$m].First + 1).Insert($same[$m].First, $v)
            }
            continue
        }
        $line = (ConvertTo-KitJsonValue $k) + ': ' + $v
        $end = Get-KitJsonEnd $Text
        if ($members.Count -eq 0) {
            $Text = $Text.Insert($end, "    $line$nl").Insert($Text.IndexOf('{') + 1, $nl)
            $Text = $Text -replace "\{$([regex]::Escape($nl))$([regex]::Escape($nl))    ", "{$nl    "
            continue
        }
        $last = $members[-1]
        $ind = Get-KitIndent $Text $last.First
        if ($ind -eq '') { $ind = '    ' }
        # After the last value: its comma (one is added when there is none), then the rest of its line (a comment).
        $p = $last.Last + 1; $j = $p
        while ($j -lt $Text.Length -and ($Text[$j] -eq ' ' -or $Text[$j] -eq "`t")) { $j++ }
        if ($j -lt $Text.Length -and $Text[$j] -eq ',') { $p = $j + 1 } else { $Text = $Text.Insert($p, ','); $p++; $end++ }
        $eol = $Text.IndexOf("`n", $p); if ($eol -lt 0) { $eol = $Text.Length }
        if ($eol -gt 0 -and $Text[$eol - 1] -eq "`r") { $eol-- }
        if ($end -lt $eol) { $Text = $Text.Insert($end, "$nl$ind$line$nl") }
        else { $Text = $Text.Insert($eol, "$nl$ind$line") }
    }
    try { $null = $Text | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { throw "the merged text isn't JSON: $($_.Exception.Message.Split("`n")[0])" }
    $Text
}

Export-ModuleMember -Function Get-KitJsonMember, Get-KitIndent, Merge-KitJsonText
