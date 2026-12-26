# wiscokit: fzf's pickers as PSReadLine key handlers, no module (from home/dot_local/share/wiscokit/ps/fzf.ps1).
# Ctrl+T puts the files picked at the cursor, Alt+C goes to the folder picked, Alt+R (when $kitFzfHistory is set:
# no history tool holds the history) puts a line of the history in place of the line. fzf walks the folders
# itself (--walker), so no fd is needed. kit.ps1 dot-sources this only when fzf and PSReadLine are there.

function Invoke-KitFzfPick {
    # fzf's choice as lines; nothing when Esc was pressed. fzf draws on the console itself, only its answer is read.
    param([string[]]$Arguments, [string[]]$InputLines)
    $out = if ($null -ne $InputLines) { $InputLines | & fzf --height 40% --reverse @Arguments } else { & fzf --height 40% --reverse @Arguments }
    [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
    @($out | Where-Object { $_ })
}

function ConvertTo-KitFzfArgument([string]$Path) {
    # A path as one argument: quoted when it holds a space or a character PowerShell reads otherwise.
    if ($Path -match '[\s''"`$&|;(){}@,<>#]') { "'" + $Path.Replace("'", "''") + "'" } else { $Path }
}

Set-PSReadLineKeyHandler -Chord 'Ctrl+t' -BriefDescription 'fzf: a file' -Description 'Puts the files picked in fzf at the cursor' -ScriptBlock {
    $pick = Invoke-KitFzfPick -Arguments @('--multi', '--walker', 'file,follow,hidden', '--walker-skip', '.git,node_modules')
    if ($pick.Count -gt 0) { [Microsoft.PowerShell.PSConsoleReadLine]::Insert((($pick | ForEach-Object { ConvertTo-KitFzfArgument $_ }) -join ' ')) }
}

Set-PSReadLineKeyHandler -Chord 'Alt+c' -BriefDescription 'fzf: a folder' -Description 'Goes to the folder picked in fzf' -ScriptBlock {
    $pick = Invoke-KitFzfPick -Arguments @('--walker', 'dir,follow,hidden', '--walker-skip', '.git,node_modules')
    if ($pick.Count -gt 0) {
        Set-Location -LiteralPath $pick[0]
        [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
    }
}

if ($kitFzfHistory) {
    Set-PSReadLineKeyHandler -Chord 'Alt+r' -BriefDescription 'fzf: the history' -Description 'Puts a line of the history picked in fzf in place of the line' -ScriptBlock {
        $line = $null; $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
        $file = (Get-PSReadLineOption).HistorySavePath
        $lines = if (Test-Path -LiteralPath $file) { [IO.File]::ReadAllLines($file) } else { @() }
        # newest first, each line once
        $seen = [Collections.Generic.HashSet[string]]::new()
        $list = for ($i = $lines.Count - 1; $i -ge 0; $i--) { if ($lines[$i] -and $seen.Add($lines[$i])) { $lines[$i] } }
        $pick = Invoke-KitFzfPick -Arguments @('--scheme=history', '--no-sort', '--query', $line) -InputLines @($list)
        if ($pick.Count -gt 0) {
            [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert($pick[0])
        }
    }
}
