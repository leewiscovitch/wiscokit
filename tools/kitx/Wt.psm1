# kitx wt-actions: Shift+Enter in Windows Terminal sends Esc+Enter (a new line in Claude Code and other line
# editors). Windows Terminal keeps its settings in one file it also writes itself, so the kit edits it in place:
# its two entries (the action, its key) are found by their id and nothing else is touched, comments included.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'Block.psm1')

$script:Id = 'User.wiscokit.newline'
$script:Keys = 'shift+enter'
$script:ActionText = '{ "command": { "action": "sendInput", "input": "\u001b\r" }, "id": "' + $script:Id + '" }'
$script:KeyText = '{ "id": "' + $script:Id + '", "keys": "' + $script:Keys + '" }'

function Get-KitWtSettingsPath {
    # Windows Terminal's settings.json: the Store's, then Preview's, then an unpackaged install's. $null when none.
    if (-not $env:LOCALAPPDATA) { return $null }
    $c = @(
        'Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/settings.json'
        'Packages/Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe/LocalState/settings.json'
        'Microsoft/Windows Terminal/settings.json'
    ) | ForEach-Object { Join-Path $env:LOCALAPPDATA $_ }
    $c | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

function Get-KitJsonMember([string]$Text) {
    # The top-level object's members of a JSON text with comments: name, the value's first and last index.
    # Arrays at the top level are walked for their items too (Items: first and last index of each).
    $members = [Collections.Generic.List[object]]::new()
    $depth = 0; $i = 0; $n = $Text.Length
    $key = $null; $valStart = -1; $lastString = $null; $items = $null; $itemStart = -1; $open = -1
    while ($i -lt $n) {
        $ch = $Text[$i]
        if ($ch -eq '/' -and $i + 1 -lt $n -and $Text[$i + 1] -eq '/') { $j = $Text.IndexOf("`n", $i); $i = if ($j -lt 0) { $n } else { $j }; continue }
        if ($ch -eq '/' -and $i + 1 -lt $n -and $Text[$i + 1] -eq '*') { $j = $Text.IndexOf('*/', $i + 2); $i = if ($j -lt 0) { $n } else { $j + 2 }; continue }
        if ($ch -eq '"') {
            $s = $i; $i++
            while ($i -lt $n -and $Text[$i] -ne '"') { if ($Text[$i] -eq '\') { $i++ }; $i++ }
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
                $e = $i - 1; while ($e -gt $itemStart -and [char]::IsWhiteSpace($Text[$e])) { $e-- }
                $items.Add([pscustomobject]@{ First = $itemStart; Last = $e }); $itemStart = -1
            }
            if ($depth -eq 1 -and $null -ne $key) {
                # A plain value as the object's last member: it ends before the `}`.
                $e = $i - 1; while ($e -gt $valStart -and [char]::IsWhiteSpace($Text[$e])) { $e-- }
                $members.Add([pscustomobject]@{ Name = $key; First = $valStart; Last = $e; Open = -1; Items = $null }); $key = $null
            }
            $depth--
            if ($depth -eq 2 -and $null -ne $items -and $itemStart -ge 0) { $items.Add([pscustomobject]@{ First = $itemStart; Last = $i }); $itemStart = -1 }
            if ($depth -eq 1 -and $null -ne $key) {
                $members.Add([pscustomobject]@{ Name = $key; First = $valStart; Last = $i; Open = $open; Items = $items })
                $key = $null; $items = $null; $open = -1
            }
            $i++; continue
        }
        if ($ch -eq ',' -and $depth -eq 2 -and $null -ne $items -and $itemStart -ge 0) {
            $items.Add([pscustomobject]@{ First = $itemStart; Last = $i - 1 }); $itemStart = -1
        }
        if ($ch -eq ',' -and $depth -eq 1 -and $null -ne $key) {
            $members.Add([pscustomobject]@{ Name = $key; First = $valStart; Last = $i - 1; Open = -1; Items = $null })
            $key = $null
        }
        if ($depth -eq 2 -and $null -ne $items -and $itemStart -lt 0 -and -not [char]::IsWhiteSpace($ch) -and $ch -ne ',') { $itemStart = $i }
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

function Add-KitWtItem([string]$Text, [string]$Name, [string]$Item, [string]$Nl) {
    # $Item as the first entry of the top-level array $Name; the array is added after the first `{` when missing.
    $m = Get-KitJsonMember $Text | Where-Object Name -EQ $Name | Select-Object -First 1
    if ($m -and $m.Open -ge 0) {
        $ind = Get-KitIndent $Text $m.Open
        $inner = if ($ind -match '\t') { "$ind`t" } else { "$ind    " }
        if (@($m.Items).Count -gt 0) { return $Text.Insert($m.Open + 1, "$Nl$inner$Item,") }
        return $Text.Remove($m.Open, $m.Last - $m.Open + 1).Insert($m.Open, "[$Nl$inner$Item$Nl$ind]")
    }
    if ($m) { throw "$Name is no list" }
    $top = $Text.IndexOf('{')
    $rest = @(Get-KitJsonMember $Text).Count -gt 0
    $comma = if ($rest) { ',' } else { '' }
    $Text.Insert($top + 1, "$Nl    `"$Name`": [$Nl        $Item$Nl    ]$comma")
}

function Get-KitWtTextWithout([string]$Text, [string]$Name) {
    # Every entry of the top-level array $Name whose id is the kit's, with its comma.
    $m = Get-KitJsonMember $Text | Where-Object Name -EQ $Name | Select-Object -First 1
    if (-not $m -or $null -eq $m.Items) { return $Text }
    $items = @($m.Items)
    for ($k = $items.Count - 1; $k -ge 0; $k--) {
        $it = $items[$k]
        $o = $Text.Substring($it.First, $it.Last - $it.First + 1) | ConvertFrom-Json -ErrorAction SilentlyContinue
        if (-not $o -or -not ($o.PSObject.Properties.Name -contains 'id') -or $o.id -ne $script:Id) { continue }
        $start = $Text.LastIndexOf("`n", $it.First) + 1
        if ($Text.Substring($start, $it.First - $start).Trim() -ne '') { $start = $it.First }
        $end = $it.Last + 1
        $j = $end; while ($j -lt $Text.Length -and ($Text[$j] -eq ' ' -or $Text[$j] -eq "`t")) { $j++ }
        if ($j -lt $Text.Length -and $Text[$j] -eq ',') { $end = $j + 1 }
        elseif ($k -gt 0) {
            # The last entry: the comma before it goes instead.
            $p = $Text.LastIndexOf(',', $it.First); if ($p -gt $items[$k - 1].Last) { $start = $p; $end = $it.Last + 1 }
        }
        # The line ending after a whole removed line goes with it.
        if ($start -eq ($Text.LastIndexOf("`n", [Math]::Max(0, $start - 1)) + 1) -and $Text.Substring($end).StartsWith("`r`n")) { $end += 2 }
        elseif ($start -eq ($Text.LastIndexOf("`n", [Math]::Max(0, $start - 1)) + 1) -and $Text.Substring($end).StartsWith("`n")) { $end += 1 }
        $Text = $Text.Remove($start, $end - $start)
    }
    $Text
}

function Get-KitWtState($Json) {
    # What the file has: the kit's action and key, and what else holds shift+enter.
    $actions = @(if ($Json.PSObject.Properties.Name -contains 'actions') { $Json.actions })
    $binds = @(if ($Json.PSObject.Properties.Name -contains 'keybindings') { $Json.keybindings })
    $has = { param($o, $n) $o -and $o.PSObject.Properties.Name -contains $n }
    $action = $actions | Where-Object { & $has $_ 'id' } | Where-Object id -EQ $script:Id | Select-Object -First 1
    $key = $binds | Where-Object { (& $has $_ 'id') -and (& $has $_ 'keys') } | Where-Object { $_.id -eq $script:Id -and $_.keys -eq $script:Keys } | Select-Object -First 1
    $other = @($binds + $actions | Where-Object { (& $has $_ 'keys') -and $_.keys -eq $script:Keys } |
        Where-Object { -not ((& $has $_ 'id') -and $_.id -eq $script:Id) })
    $right = $action -and (& $has $action 'command') -and $action.command.action -eq 'sendInput' -and $action.command.input -eq "`e`r"
    [pscustomobject]@{ Action = [bool]$action; ActionRight = [bool]$right; Key = [bool]$key; Other = $other }
}

function Invoke-KitWtAction {
    # Adds (or with -Remove takes out) the kit's Shift+Enter; -Dry says what it would do. A changed file is copied
    # beside itself first (settings.json.wiscokit-<UTC time>.bak).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param([string]$Path, [switch]$Dry, [switch]$Remove)
    $op = if ($Remove) { 'remove shift+enter from windows terminal' } else { 'add shift+enter to windows terminal' }
    if (-not $Path) { $Path = Get-KitWtSettingsPath }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) {
        Stop-Kit "read windows terminal's settings" "no file $(if ($Path) { $Path } else { 'settings.json (start Windows Terminal once)' })" 1
    }
    $f = Read-KitText $Path
    try { $json = $f.Text | ConvertFrom-Json -ErrorAction Stop }
    catch { Stop-Kit "read windows terminal's settings" "$Path is no JSON: $($_.Exception.Message)" 1 }
    $st = Get-KitWtState $json
    $text = $f.Text
    if ($Remove) {
        if (-not $st.Action -and -not (@($json.keybindings | Where-Object { $_ -and $_.PSObject.Properties.Name -contains 'id' -and $_.id -eq $script:Id }).Count)) {
            "nothing to change: $Path has no Shift+Enter of the kit's"; return
        }
        $text = Get-KitWtTextWithout (Get-KitWtTextWithout $text 'keybindings') 'actions'
        $what = "would remove the kit's Shift+Enter from $Path"
    } else {
        if ($st.Other.Count -gt 0) {
            $o = $st.Other[0]; $who = if ($o.PSObject.Properties.Name -contains 'id') { $o.id } else { $o.command | ConvertTo-Json -Compress }
            Stop-Kit $op "$($script:Keys) is bound to $who in $Path" 1
        }
        if ($st.Action -and -not $st.ActionRight) { Stop-Kit $op "the action $($script:Id) in $Path was changed: remove it with --remove, then add it again" 1 }
        if ($st.Action -and $st.Key) { "nothing to change: $Path has the kit's Shift+Enter"; return }
        if (-not $st.Key) { $text = Add-KitWtItem $text 'keybindings' $script:KeyText $f.Nl }
        if (-not $st.Action) { $text = Add-KitWtItem $text 'actions' $script:ActionText $f.Nl }
        $what = "would add Shift+Enter (sendInput Esc+Enter, id $($script:Id)) to $Path"
    }
    try { $check = Get-KitWtState ($text | ConvertFrom-Json -ErrorAction Stop) }
    catch { Stop-Kit $op "the edited text is no JSON (nothing written): $($_.Exception.Message)" 1 }
    if ($Remove -and $check.Action) { Stop-Kit $op "the action is still there after the edit (nothing written)" 1 }
    if (-not $Remove -and -not ($check.Action -and $check.Key)) { Stop-Kit $op "the entries are missing after the edit (nothing written)" 1 }
    if ($Dry) { $what; return }
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ'); $bak = "$Path.wiscokit-$stamp.bak"; $k = 1
    while (Test-Path -LiteralPath $bak) { $bak = "$Path.wiscokit-$stamp-$k.bak"; $k++ }
    [IO.File]::WriteAllBytes($bak, [byte[]]$f.Bytes)
    Write-KitText $f $Path $text | Out-Null
    $what -replace '^would remove', 'removed' -replace '^would add', 'added'
    "backup: $bak"
}

Export-ModuleMember -Function Invoke-KitWtAction, Get-KitWtSettingsPath
