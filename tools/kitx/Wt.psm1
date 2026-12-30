# Windows Terminal's settings.json, a file Windows Terminal also writes itself: the kit edits it in place, by key and
# by entry, and nothing else is touched, comments included.
# kitx wt-actions: Shift+Enter sends Esc+Enter (a new line in Claude Code and other line editors); its two entries
# (the action, its key) are found by their id.
# kitx wt-profiles: the four PowerShell profiles of the kit's fragment first in the list, PowerShell 7 the default, every
# other plain PowerShell hidden (a fragment can do neither); what was changed is recorded beside the file for --remove.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'Block.psm1')
Import-Module (Join-Path $PSScriptRoot 'Json.psm1')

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

function Get-KitWtTextWithoutItem([string]$Text, [object[]]$Items, [int]$K) {
    # $Text without the list's entry $K, with its comma and, when it stood on lines of its own, its line ending.
    $it = $Items[$K]
    $start = $Text.LastIndexOf("`n", $it.First) + 1
    if ($Text.Substring($start, $it.First - $start).Trim() -ne '') { $start = $it.First }
    $end = $it.Last + 1
    $j = $end; while ($j -lt $Text.Length -and ($Text[$j] -eq ' ' -or $Text[$j] -eq "`t")) { $j++ }
    if ($j -lt $Text.Length -and $Text[$j] -eq ',') { $end = $j + 1 }
    elseif ($K -gt 0) {
        # The last entry: the comma before it goes instead.
        $p = $Text.LastIndexOf(',', $it.First); if ($p -gt $Items[$K - 1].Last) { $start = $p; $end = $it.Last + 1 }
    }
    # The line ending after a whole removed line goes with it.
    if ($start -eq ($Text.LastIndexOf("`n", [Math]::Max(0, $start - 1)) + 1) -and $Text.Substring($end).StartsWith("`r`n")) { $end += 2 }
    elseif ($start -eq ($Text.LastIndexOf("`n", [Math]::Max(0, $start - 1)) + 1) -and $Text.Substring($end).StartsWith("`n")) { $end += 1 }
    $Text.Remove($start, $end - $start)
}

function Save-KitWtText($File, [string]$Path, [string]$Text) {
    # Writes the edited text, the file as it was kept beside it first; the backup's path.
    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ'); $bak = "$Path.wiscokit-$stamp.bak"; $k = 1
    while (Test-Path -LiteralPath $bak) { $bak = "$Path.wiscokit-$stamp-$k.bak"; $k++ }
    [IO.File]::WriteAllBytes($bak, [byte[]]$File.Bytes)
    Write-KitText $File $Path $Text | Out-Null
    $bak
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
        $Text = Get-KitWtTextWithoutItem $Text $items $k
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
    $bak = Save-KitWtText $f $Path $text
    $what -replace '^would remove', 'removed' -replace '^would add', 'added'
    "backup: $bak"
}

# The profiles

$script:KitSource = 'wiscokit'   # the fragment's folder name: Windows Terminal's `source` of its profiles
$script:InboxPs = '{61c54bbd-c2c6-5271-96e7-009a87ff44bf}'       # Windows Terminal's own Windows PowerShell
$script:GeneratedPs = '{574e775e-4f2a-5b96-ac1e-a2962a402336}'   # the PowerShell it generates for pwsh
$script:PsSource = 'Windows.Terminal.PowershellCore'

function Get-KitWtWanted {
    # The kit's profiles (home/.chezmoidata/terminal-profiles.json), the default one first.
    (Get-Content -Raw (Join-Path (Get-KitRoot) 'home/.chezmoidata/terminal-profiles.json') | ConvertFrom-Json).kit_terminal_profiles
}

function Get-KitWtList([string]$Text) {
    # The profiles' list by position in $Text: Open (its `[`) and Items (First, Last); $null when there is none.
    $p = Get-KitJsonMember $Text | Where-Object Name -EQ 'profiles' | Select-Object -Last 1
    if (-not $p) { return $null }
    $at = 0
    if ($p.Open -lt 0) {
        if ($Text[$p.First] -ne '{') { throw 'profiles is no object' }
        $at = $p.First
        $p = Get-KitJsonMember $Text.Substring($p.First, $p.Last - $p.First + 1) | Where-Object Name -EQ 'list' | Select-Object -Last 1
        if (-not $p) { return $null }
        if ($p.Open -lt 0) { throw 'profiles.list is no list' }
    }
    [pscustomobject]@{
        Open  = $at + $p.Open
        Items = @($p.Items | ForEach-Object { [pscustomobject]@{ First = $at + $_.First; Last = $at + $_.Last } })
    }
}

function Test-KitWtPlainPowerShell($O) {
    # A profile that only starts a PowerShell: the one Windows Terminal ships, one it generated, the kit's old one, or
    # one made by hand that runs pwsh or powershell with no argument but -NoLogo. One that runs something in it is not.
    if ($O['source']) { return $O['source'] -in $script:PsSource, $script:KitSource }
    if ($O['guid'] -eq $script:InboxPs -and -not $O['commandline']) { return $true }
    "$($O['commandline'])" -match '^\s*"?(?:(?:(?!\.exe\s)[^"])*[\\/])?(?:pwsh|powershell)(?:\.exe)?"?\s*(?:-nologo\s*)?$'
}

function Get-KitWtProfilePlan([string]$Text) {
    # What $Text's settings lack of the wanted state: Add (the kit's profiles not listed), Show (listed, but hidden), Hide
    # (the other plain PowerShells shown), Generated (the generated PowerShell isn't listed yet), Default (its value now,
    # when it isn't the kit's). Throws when the settings can't be read.
    $json = $Text | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($json -isnot [Collections.IDictionary]) { throw 'it is no JSON object' }
    $list = Get-KitWtList $Text
    $have = @(if ($list) { foreach ($it in $list.Items) { $Text.Substring($it.First, $it.Last - $it.First + 1) | ConvertFrom-Json -AsHashtable -ErrorAction Stop } })
    foreach ($o in $have) { if ($o -isnot [Collections.IDictionary]) { throw 'an entry of the profiles is no object' } }
    $want = @(Get-KitWtWanted)
    $rows = @(for ($k = 0; $k -lt $have.Count; $k++) {
            $o = $have[$k]
            [pscustomobject]@{ Index = $k; Id = $(if ($o['guid']) { $o['guid'] } else { $o['name'] }); Name = $o['name']; Hidden = [bool]$o['hidden']
                Kit = $o['guid'] -in $want.guid; Plain = (Test-KitWtPlainPowerShell $o) }
        })
    $ids = @($rows | ForEach-Object Id)
    [pscustomobject]@{
        Rows      = $rows
        Add       = @($want | Where-Object { $_.guid -notin $ids })
        Show      = @($rows | Where-Object { $_.Kit -and $_.Hidden })
        Hide      = @($rows | Where-Object { -not $_.Kit -and $_.Plain -and -not $_.Hidden })
        Generated = $script:GeneratedPs -notin $ids
        Default   = $json['defaultProfile']
        IsDefault = $json['defaultProfile'] -eq $want[0].guid
    }
}

function Get-KitWtTextHidden([string]$Text, [int[]]$Index, [bool]$Hidden, [string]$Nl) {
    # $Text with the key hidden of the profiles' entries $Index set, from the last on, so the positions stay right.
    $items = (Get-KitWtList $Text).Items
    foreach ($k in ($Index | Sort-Object -Descending)) {
        $it = $items[$k]
        $old = $Text.Substring($it.First, $it.Last - $it.First + 1)
        $new = Merge-KitJsonText $old @{ hidden = $Hidden }
        if (-not $old.Contains("`n")) { $new = $new.Replace("`n", $Nl) }
        $Text = $Text.Remove($it.First, $old.Length).Insert($it.First, $new)
    }
    $Text
}

function Add-KitWtProfileEntry([string]$Text, [object[]]$Entry, [string]$Nl) {
    # $Text with the entries first in the profiles' list, one a line; the list is made when there is none.
    $list = Get-KitWtList $Text
    if (-not $list) {
        $p = Get-KitJsonMember $Text | Where-Object Name -EQ 'profiles' | Select-Object -Last 1
        if (-not $p) { return Merge-KitJsonText $Text @{ profiles = [ordered]@{ list = $Entry } } }
        $old = $Text.Substring($p.First, $p.Last - $p.First + 1)
        return $Text.Remove($p.First, $old.Length).Insert($p.First, (Merge-KitJsonText $old @{ list = $Entry }))
    }
    $ind = Get-KitIndent $Text $list.Open
    $inner = if ($ind -match '\t') { "$ind`t" } else { "$ind    " }
    $lines = ($Entry | ForEach-Object { "$Nl$inner$(ConvertTo-Json -InputObject $_ -Compress)" }) -join ','
    $Text.Insert($list.Open + 1, $lines + $(if ($list.Items.Count) { ',' } else { "$Nl$ind" }))
}

function Read-KitWtRecord([string]$Path) {
    # What an earlier run changed (`<settings.json>.wiscokit-profiles.json`): the default before it, the profiles it hid.
    $rec = "$Path.wiscokit-profiles.json"
    if (-not (Test-Path -LiteralPath $rec)) { return $null }
    try { Get-Content -Raw -LiteralPath $rec | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
    catch { Stop-Kit "read the profiles' record" "$rec is no JSON: $($_.Exception.Message)" 1 }
}

function Invoke-KitWtProfile {
    # The kit's four PowerShells in Windows Terminal's settings.json (or with -Remove, what it changed put back); -Dry
    # says each change. A changed file is copied beside itself first.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param([string]$Path, [switch]$Dry, [switch]$Remove)
    $op = if ($Remove) { "take the profiles out of windows terminal" } else { "set windows terminal's profiles" }
    if (-not $Path) { $Path = Get-KitWtSettingsPath }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) {
        Stop-Kit "read windows terminal's settings" "no file $(if ($Path) { $Path } else { 'settings.json (start Windows Terminal once)' })" 1
    }
    $f = Read-KitText $Path
    try { $plan = Get-KitWtProfilePlan $f.Text }
    catch { Stop-Kit "read windows terminal's settings" "$Path is no JSON the kit can edit: $($_.Exception.Message)" 1 }
    $rec = Read-KitWtRecord $Path
    $text = $f.Text; $name = (Get-KitWtWanted)[0].name
    $say = [Collections.Generic.List[string]]::new()
    try {
        if ($Remove) {
            $kit = @($plan.Rows | Where-Object Kit)
            if (-not $rec -and -not $kit.Count) { "nothing to change: $Path has none of the kit's profiles"; return }
            # without the record: Windows Terminal's own two
            if (-not $rec) { $rec = @{ defaultProfile = $script:InboxPs; hidden = @($script:InboxPs, $script:GeneratedPs) } }
            $show = @($plan.Rows | Where-Object { $_.Hidden -and -not $_.Kit -and $_.Id -in $rec.hidden })
            if ($show.Count) { $text = Get-KitWtTextHidden $text @($show | ForEach-Object Index) $false $f.Nl }
            foreach ($s in $show) { $say.Add("show $($s.Name) again") }
            $items = @(if ($kit.Count) { (Get-KitWtList $text).Items })
            for ($k = $kit.Count - 1; $k -ge 0; $k--) { $text = Get-KitWtTextWithoutItem $text $items $kit[$k].Index }
            foreach ($s in $kit) { $say.Add("remove $($s.Name)") }
            if ($plan.IsDefault) {
                $text = Merge-KitJsonText $text @{ defaultProfile = $rec.defaultProfile }
                $say.Add("make $($rec.defaultProfile) the default again")
            }
        } else {
            $shown = @($plan.Show | ForEach-Object Index)
            if ($plan.Hide.Count) { $text = Get-KitWtTextHidden $text @($plan.Hide | ForEach-Object Index) $true $f.Nl }
            if ($shown.Count) { $text = Get-KitWtTextHidden $text $shown $false $f.Nl }
            $new = @($plan.Add | ForEach-Object { [ordered]@{ guid = $_.guid; hidden = $false; name = $_.name; source = $script:KitSource } })
            if ($plan.Generated) { $new += [ordered]@{ guid = $script:GeneratedPs; hidden = $true; name = 'PowerShell'; source = $script:PsSource } }
            if ($new.Count) { $text = Add-KitWtProfileEntry $text $new $f.Nl }
            if (-not $plan.IsDefault) { $text = Merge-KitJsonText $text @{ defaultProfile = (Get-KitWtWanted)[0].guid } }
            foreach ($s in $plan.Add) { $say.Add("add $($s.name)") }
            foreach ($s in $plan.Show) { $say.Add("show $($s.Name)") }
            foreach ($s in $plan.Hide) { $say.Add("hide $($s.Name)") }
            if ($plan.Generated) { $say.Add('hide the PowerShell that Windows Terminal generates') }
            if (-not $plan.IsDefault) { $say.Add("make $name the default") }
            if (-not $say.Count) { "nothing to change: $Path has the kit's PowerShells, $name the default"; return }
        }
        $check = Get-KitWtProfilePlan $text
    } catch { Stop-Kit $op "the edit of $Path went wrong (nothing written): $($_.Exception.Message)" 1 }
    $left = if ($Remove) { @($check.Rows | Where-Object Kit).Count } else { $check.Add.Count + $check.Show.Count + $check.Hide.Count + [int]$check.Generated + [int](-not $check.IsDefault) }
    if ($left) { Stop-Kit $op "$left of the changes are missing after the edit (nothing written)" 1 }
    if ($Dry) { $say | ForEach-Object { "would $_" }; "in $Path"; return }
    $recFile = "$Path.wiscokit-profiles.json"
    if (-not $Remove) {
        # An earlier record's default stays: it is the one from before the kit.
        $was = if ($rec) { $rec } else { @{ defaultProfile = $(if ($plan.Default -and -not $plan.IsDefault) { $plan.Default } else { $script:InboxPs }); hidden = @() } }
        $hid = @(@($was.hidden) + @($plan.Hide | ForEach-Object Id) + @(if ($plan.Generated) { $script:GeneratedPs }) | Where-Object { $_ } | Select-Object -Unique)
        $o = [ordered]@{ '$help' = 'Written by kitx wt-profiles: what it changed in the settings.json beside it; kitx wt-profiles --remove reads it'
            defaultProfile = $was.defaultProfile; hidden = $hid }
        [IO.File]::WriteAllText($recFile, (ConvertTo-Json -InputObject $o) + "`n")
    }
    $bak = if ($text -cne $f.Text) { Save-KitWtText $f $Path $text }
    if ($Remove) { Remove-Item -LiteralPath $recFile -Force -ErrorAction Ignore }
    $say | ForEach-Object { "done: $_" }
    "in $Path"
    if ($bak) { "backup: $bak" }
}

function Get-KitWtProfileRow {
    # kitx doctor's row. A difference is a warning: the person may have chosen another default or shown a profile since.
    param([Parameter(Mandatory)][hashtable]$Data, [string]$Path)
    $row = { param($S, $D) [pscustomobject]@{ Name = 'terminal profiles'; State = $S; Detail = $D } }
    if ($Data['terminal_profiles'] -ne 'on') { return & $row 'off' 'terminal_profiles is off' }
    if ($Data.ContainsKey('desktop') -and -not $Data.desktop) { return & $row 'off' 'desktop only' }
    if (-not $Path) { $Path = Get-KitWtSettingsPath }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return & $row 'off' 'Windows Terminal has no settings.json yet' }
    try { $p = Get-KitWtProfilePlan (Read-KitText $Path).Text } catch { return & $row 'warn' "$Path is no JSON the kit can edit" }
    $n = $p.Add.Count + $p.Show.Count + $p.Hide.Count + [int]$p.Generated + [int](-not $p.IsDefault)
    if ($n) { return & $row 'warn' "$n difference(s) from the kit's: kitx wt-profiles --dry lists them" }
    & $row 'ok' "the kit's PowerShells, $((Get-KitWtWanted)[0].name) the default"
}

Export-ModuleMember -Function Invoke-KitWtAction, Invoke-KitWtProfile, Get-KitWtProfileRow, Get-KitWtSettingsPath
