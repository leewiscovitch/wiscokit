# The cheat sheet as data: keys/*.json against the schema and the checks, chords in each app's spelling, the
# generated files current and made the same twice, every default held to the app itself (WezTerm's show-keys,
# PSReadLine's handlers, VS Code's default keybindings as captured from VS Code), `kitx keys show` and `step`, and
# VS Code's two files applied (settings.json with comments merged, one that isn't JSON left alone).
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:kitx = Join-Path $script:root 'tools/kitx.ps1'
    Import-Module (Join-Path $script:root 'tools/kitx/Keys.psm1') -Force
    Import-Module (Join-Path $script:root 'tools/kitx/Json.psm1') -Force
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "keys-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null
    $script:wez = if ($env:KIT_WEZTERM) { $env:KIT_WEZTERM } else { (Get-Command wezterm -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
    $script:sys = if ($IsWindows) { 'windows' } else { 'linux' }

    function script:Kitx([string[]]$A, [string]$Home_) {
        $saved = @{ HOME = $env:HOME; USERPROFILE = $env:USERPROFILE }
        try {
            if ($Home_) { $env:HOME = $Home_; if ($IsWindows) { $env:USERPROFILE = $Home_ } }
            $out = & pwsh -NoProfile -File $script:kitx @A 2>&1
            [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
        } finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
    }
    function script:NewDir {
        $d = Join-Path $script:tmp ([guid]::NewGuid().ToString()); New-Item -ItemType Directory $d | Out-Null; $d
    }
    function script:KeysCopy {
        # A copy of keys/ to break on purpose.
        $d = NewDir
        Copy-Item (Join-Path $script:root 'keys/*.json') $d
        $d
    }
    function script:Edit([string]$Dir, [string]$App, [scriptblock]$Change) {
        $f = Join-Path $Dir "$App.json"
        $j = Get-Content -Raw $f | ConvertFrom-Json
        & $Change $j
        Set-Content -LiteralPath $f -Value (ConvertTo-Json -InputObject $j -Depth 20)
    }
    function script:Entry($Data, [string]$Id) { $Data.entries | Where-Object id -EQ $Id }
    function script:Problems([string]$Dir) { @(Test-KitKeys -Dir $Dir) }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'the data' {
    It 'passes every check' {
        @(Test-KitKeys) | Should -BeNullOrEmpty
    }
    It 'has at most six keys at step 1 an app, and about thirty an app' {
        foreach ($d in Get-KitKeys) {
            @($d.entries | Where-Object step -EQ 1).Count | Should -BeLessOrEqual 6 -Because $d.app
            @($d.entries).Count | Should -BeGreaterOrEqual 25 -Because $d.app
        }
    }
    It 'sets the leader in one place: keys/wezterm.json' {
        (Get-KitKeys wezterm).leader.keys | Should -Be 'Ctrl+A'
        (Get-KitKeys wezterm).leader.timeout_ms | Should -Be 1500
    }
}

Describe 'kitx keys check refuses' {
    It 'an id twice' {
        $d = KeysCopy
        Edit $d wezterm { param($j) (Entry $j 'wezterm.split-down').id = 'wezterm.split-right' }
        (Problems $d) -join "`n" | Should -Match 'keys/wezterm.json: wezterm.split-right: the id is there twice'
    }
    It 'a chord bound twice in one app and context' {
        $d = KeysCopy
        Edit $d wezterm { param($j) (Entry $j 'wezterm.zoom').keys = 'Leader c' }
        (Problems $d) -join "`n" | Should -Match 'wezterm.new-tab: Leader c on (windows|linux) is wezterm.zoom''s too'
    }
    It 'a chord bound twice through a range' {
        $d = KeysCopy
        Edit $d wezterm { param($j) (Entry $j 'wezterm.zoom').keys = 'Leader 3' }
        (Problems $d) -join "`n" | Should -Match 'wezterm.tab-by-number: Leader 1..9 on windows is wezterm.zoom''s too'
    }
    It 'the same chord in two VS Code contexts is fine' {
        $d = KeysCopy
        Edit $d vscode { param($j) $j.entries += [pscustomobject]@{ id = 'vscode.other'; keys = 'Shift+Enter'; does = 'Do it elsewhere'; group = 'Terminal'; step = 5; bind = [pscustomobject]@{ command = 'x.y'; when = 'editorFocus' } } }
        Problems $d | Should -BeNullOrEmpty
    }
    It 'a step 6' {
        $d = KeysCopy
        Edit $d psreadline { param($j) (Entry $j 'psreadline.undo').step = 6 }
        (Problems $d) -join "`n" | Should -Match 'keys/psreadline.json: psreadline.undo: .*at most 5'
    }
    It 'a does of 61 characters' {
        $d = KeysCopy
        Edit $d vscode { param($j) (Entry $j 'vscode.zen').does = 'A' * 61 }
        (Problems $d) -join "`n" | Should -Match 'keys/vscode.json: vscode.zen: .*at most 60 characters'
    }
    It 'a seventh key at step 1' {
        $d = KeysCopy
        Edit $d vscode { param($j) (Entry $j 'vscode.zen').step = 1 }
        (Problems $d) -join "`n" | Should -Match 'keys/vscode.json: 7 keys at step 1 \(at most six\)'
    }
    It 'an entry with both a bind and a default, or neither' {
        $d = KeysCopy
        Edit $d psreadline {
            param($j)
            (Entry $j 'psreadline.undo') | Add-Member bind ([pscustomobject]@{ function = 'Undo' })
            (Entry $j 'psreadline.redo').PSObject.Properties.Remove('default')
        }
        $p = (Problems $d) -join "`n"
        $p | Should -Match 'psreadline.undo: one of bind .* not bind and default'
        $p | Should -Match 'psreadline.redo: one of bind .* not none'
    }
    It 'a bind that does not render: no such PSReadLine function, no such fzf.ps1 function, a range with args' {
        $d = KeysCopy
        Edit $d psreadline { param($j) (Entry $j 'psreadline.menu-complete').bind.function = 'NoSuchThing' }
        Edit $d psreadline { param($j) (Entry $j 'psreadline.new-line-alt').bind = [pscustomobject]@{ script = 'Invoke-Nothing' } }
        Edit $d wezterm { param($j) (Entry $j 'wezterm.tab-by-number').bind | Add-Member args 1 }
        $p = (Problems $d) -join "`n"
        if (Get-Module -ListAvailable PSReadLine) { $p | Should -Match "psreadline.menu-complete: PSReadLine has no function 'NoSuchThing'" }
        $p | Should -Match "psreadline.new-line-alt: fzf.ps1 has no function 'Invoke-Nothing'"
        $p | Should -Match 'wezterm.tab-by-number: a range''s action gets the key''s place'
    }
    It 'a chord the app can''t take, and a wrong name for a key' {
        $d = KeysCopy
        Edit $d vscode { param($j) (Entry $j 'vscode.zen').keys = 'Leader z' }
        Edit $d psreadline { param($j) (Entry $j 'psreadline.undo').keys = 'Ctrl+space' }
        $p = (Problems $d) -join "`n"
        $p | Should -Match "vscode.zen: 'Leader z': only WezTerm has a leader"
        $p | Should -Match "psreadline.undo: 'Ctrl\+space': the key is written Space"
    }
    It 'says so through kitx keys check, exit 1, one line an entry' {
        $d = KeysCopy
        Edit $d psreadline { param($j) (Entry $j 'psreadline.undo').step = 6 }
        $r = Kitx @('keys', 'check', '--dir', $d)
        $r.Code | Should -Be 1
        $r.Out | Should -Match 'kitx: check keys: keys/psreadline.json: psreadline.undo: '
        (Kitx @('keys', 'check')).Code | Should -Be 0
    }
}

Describe 'ConvertTo-KitChord' {
    It 'writes a chord as each app does' {
        $c = ConvertTo-KitChord 'Leader |' wezterm
        $c.key | Should -Be '|'; $c.mods | Should -Be 'LEADER|SHIFT'
        $c = ConvertTo-KitChord 'Leader Ctrl+A' wezterm
        $c.key | Should -Be 'a'; $c.mods | Should -Be 'LEADER|CTRL'
        (ConvertTo-KitChord 'Ctrl+Shift+P' wezterm).mods | Should -Be 'CTRL|SHIFT'
        (ConvertTo-KitChord 'Ctrl+K Ctrl+S' vscode) | Should -Be 'ctrl+k ctrl+s'
        (ConvertTo-KitChord 'Ctrl+Shift+`' vscode) | Should -Be 'ctrl+shift+`'
        (ConvertTo-KitChord 'Ctrl+|' vscode) | Should -Be 'ctrl+shift+\'
        (ConvertTo-KitChord 'Ctrl+Space' psreadline) | Should -Be 'Ctrl+Spacebar'
        (ConvertTo-KitChord 'Ctrl+Shift+Left' psreadline) | Should -Be 'Shift+Ctrl+LeftArrow'
        (ConvertTo-KitChord 'Alt+?' psreadline) | Should -Be 'Alt+?'
    }
    It 'refuses what the app can''t take' {
        { ConvertTo-KitChord 'Ctrl+K Ctrl+S' wezterm } | Should -Throw '*WezTerm takes one stroke*'
        { ConvertTo-KitChord 'Leader x' psreadline } | Should -Throw '*only WezTerm has a leader*'
        { ConvertTo-KitChord 'Hyper+x' vscode } | Should -Throw "*no modifier 'Hyper'*"
        { ConvertTo-KitChord 'Ctrl+Bogus' vscode } | Should -Throw "*no key 'Bogus'*"
    }
}

Describe 'kitx keys render' {
    It 'finds the generated files current (CI fails on a stale one)' {
        @(Export-KitKeys -Dry) | Should -BeNullOrEmpty
    }
    It 'changes nothing the second time, and finds a stale file' {
        $r = NewDir
        Copy-Item -Recurse (Join-Path $script:root 'keys') $r
        foreach ($p in 'home/dot_config/wezterm', 'home/dot_local/share/wiscokit/ps', 'home/.chezmoitemplates', 'docs') { New-Item -ItemType Directory -Force (Join-Path $r $p) | Out-Null }
        @(Export-KitKeys -Root $r).Count | Should -Be 5
        @(Export-KitKeys -Root $r) | Should -BeNullOrEmpty
        Add-Content (Join-Path $r 'home/dot_config/wezterm/keys.lua') '-- by hand'
        @(Export-KitKeys -Root $r -Dry) | Should -Be @('home/dot_config/wezterm/keys.lua')
    }
    It 'gives every file a first line saying it is generated' {
        foreach ($f in 'home/dot_config/wezterm/keys.lua', 'home/dot_local/share/wiscokit/ps/keys.generated.ps1', 'home/.chezmoitemplates/vscode-keybindings.json', 'docs/cheatsheet.md') {
            Get-Content (Join-Path $script:root $f) -First 1 | Should -Match 'Generated by kitx keys render from keys/' -Because $f
        }
    }
    It 'puts every bind in the generated files, and nothing else' {
        $lua = Get-Content -Raw (Join-Path $script:root 'home/dot_config/wezterm/keys.lua')
        foreach ($e in @((Get-KitKeys wezterm).entries | Where-Object { $_.PSObject.Properties.Name -contains 'bind' })) { $lua | Should -Match "-- $([regex]::Escape($e.id))\b" }
        $ps = Get-Content -Raw (Join-Path $script:root 'home/dot_local/share/wiscokit/ps/keys.generated.ps1')
        $n = @((Get-KitKeys psreadline).entries | Where-Object { $_.PSObject.Properties.Name -contains 'bind' }).Count
        ([regex]::Matches($ps, '(?m)^\s*Set-PSReadLineKeyHandler ')).Count | Should -Be $n
        $vs = Get-Content -Raw (Join-Path $script:root 'home/.chezmoitemplates/vscode-keybindings.json') | ConvertFrom-Json
        $n = @((Get-KitKeys vscode).entries | Where-Object { $_.PSObject.Properties.Name -contains 'bind' }).Count
        @($vs.windows).Count | Should -Be $n; @($vs.linux).Count | Should -Be $n
    }
}

Describe 'the defaults, held to the apps' {
    It 'WezTerm: each default is in show-keys, each bind too' {
        if (-not $script:wez) { Set-ItResult -Skipped -Because 'no WezTerm here (KIT_WEZTERM or the PATH)'; return }
        $h = NewDir
        $w = Join-Path $h '.config/wezterm'; New-Item -ItemType Directory -Force $w | Out-Null
        Copy-Item (Join-Path $script:root 'home/dot_config/wezterm/keys.lua') $w
        Set-Content (Join-Path $w 'wezterm.lua') "local k = require 'keys'; local c = require('wezterm').config_builder(); c.leader = k.leader; c.keys = k.keys; return c"
        $saved = @{ HOME = $env:HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME; USERPROFILE = $env:USERPROFILE; WEZTERM_CONFIG_FILE = $env:WEZTERM_CONFIG_FILE }
        try {
            $env:HOME = $h; $env:XDG_CONFIG_HOME = Join-Path $h '.config'; $env:WEZTERM_CONFIG_FILE = $null
            if ($IsWindows) { $env:USERPROFILE = $h }
            $out = (& $script:wez show-keys 2>&1) -join "`n"
        } finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
        $out | Should -Match "Leader: (Char\('a'\) CTRL|CTRL Char\('a'\)) 1\.5s"
        $order = 'SHIFT', 'ALT', 'CTRL', 'SUPER', 'LEADER'
        foreach ($e in (Get-KitKeys wezterm).entries) {
            $c = ConvertTo-KitChord (Get-KitEntryChord $e $script:sys) wezterm
            $mods = if ($c.mods -eq 'NONE') { '' } else { ($order | Where-Object { $c.mods.Split('|') -contains $_ }) -join ' \| ' }
            $key = [regex]::Escape($c.key) + '(?: \(Physical\))?'
            if ($c.PSObject.Properties.Name -contains 'to') { $key = [regex]::Escape($c.key) }
            $what = if ($e.PSObject.Properties.Name -contains 'default') { [regex]::Escape($e.default) } else { [regex]::Escape($e.bind.action) }
            $out | Should -Match "(?m)^\t$mods\s+$key\s+->\s+$what" -Because $e.id
        }
    }
    It 'PSReadLine: each default and each bind, with the kit''s edit mode and the generated file' {
        $gen = Join-Path $script:root 'home/dot_local/share/wiscokit/ps/keys.generated.ps1'
        $pairs = foreach ($e in @((Get-KitKeys psreadline).entries | Where-Object { $_.PSObject.Properties.Name -notcontains 'set' })) {
            $fn = if ($e.PSObject.Properties.Name -contains 'default') { $e.default } else { $e.bind.function }
            '{0}={1}' -f (ConvertTo-KitChord (Get-KitEntryChord $e $script:sys) psreadline), $fn
        }
        $code = @"
Import-Module PSReadLine; Set-PSReadLineOption -EditMode Windows; . '$($gen.Replace("'", "''"))'
`$bound = @(Get-PSReadLineKeyHandler -Bound)
foreach (`$p in @('$((@($pairs) | ForEach-Object { $_.Replace("'", "''") }) -join "','")')) {
    `$c, `$f = `$p.Split('=', 2)
    # The bound list by its own spelling (-Chord misses some on Linux, Ctrl+Alt+? among them), else -Chord.
    `$h = `$bound | Where-Object Key -CEQ `$c | Select-Object -First 1
    if (-not `$h) { `$h = Get-PSReadLineKeyHandler -Chord `$c | Select-Object -First 1 }
    if (-not `$h -or `$h.Function -ne `$f) { "WRONG `$c wants `$f, has `$(if (`$h) { `$h.Function } else { 'nothing' })" }
}
'done'
"@
        $out = (& pwsh -NoProfile -NonInteractive -Command $code 2>&1) -join "`n"
        $out | Should -Match 'done'
        $out | Should -Not -Match 'WRONG'
    }
    It 'VS Code: each default is in VS Code''s own default keybindings of this system' -ForEach @(
        @{ Sys = 'windows' }, @{ Sys = 'linux' }
    ) {
        $f = Join-Path $PSScriptRoot "fixtures/keys/vscode-defaults-$Sys.json"
        if (-not (Test-Path $f)) { Set-ItResult -Skipped -Because "no capture of VS Code's $Sys defaults yet"; return }
        $d = Get-Content -Raw $f | ConvertFrom-Json
        foreach ($e in @((Get-KitKeys vscode).entries | Where-Object { $_.PSObject.Properties.Name -contains 'default' })) {
            $k = ConvertTo-KitChord (Get-KitEntryChord $e $Sys) vscode
            @($d | Where-Object { $_.key -eq $k -and $_.command -eq $e.default }).Count | Should -BeGreaterThan 0 -Because "$($e.id): $k -> $($e.default) on $Sys"
        }
    }
}

Describe 'kitx keys show and step' {
    It 'shows only step 1 at first, two steps after step 2, everything with --all' {
        $h = NewDir
        $one = Kitx @('keys', 'show', 'wezterm') $h
        $one.Code | Should -Be 0
        $one.Out | Should -Match 'step 1 of 5'
        $one.Out | Should -Match 'Split: a new pane on the right'
        $one.Out | Should -Not -Match 'Go to the pane on the left'
        (Kitx @('keys', 'step', 'wezterm', '2') $h).Code | Should -Be 0
        Join-Path $h '.config/wiscokit/steps.json' | Should -Exist
        (Kitx @('keys', 'step', 'wezterm') $h).Out | Should -Be '2'
        $two = Kitx @('keys', 'show', 'wezterm') $h
        $two.Out | Should -Match 'Go to the pane on the left'
        $two.Out | Should -Not -Match 'Search the scrollback'
        (Kitx @('keys', 'show', 'wezterm', '--all') $h).Out | Should -Match 'Open the debug overlay'
        (Kitx @('keys', 'show', 'psreadline') $h).Out | Should -Match 'step 1 of 5'
    }
    It 'refuses a step out of range and an app it doesn''t know (exit 2)' {
        $h = NewDir
        $r = Kitx @('keys', 'step', 'wezterm', '6') $h
        $r.Code | Should -Be 2; $r.Out | Should -Match 'kitx: set the step: wezterm: 6 isn''t a step 1 to 5'
        $r = Kitx @('keys', 'show', 'emacs') $h
        $r.Code | Should -Be 2; $r.Out | Should -Match "kitx: show keys: no app 'emacs' \(wezterm, psreadline, vscode, leopardwm\)"
    }
}

Describe 'VS Code''s settings.json (comments and trailing commas)' {
    It 'gets the kit''s keys, its own and its comments kept byte for byte' {
        $t = "// mine`r`n{`r`n    // the size`r`n    `"editor.fontSize`": 15, /* big */`r`n    `"workbench.startupEditor`": `"welcomePage`",`r`n}`r`n"
        $o = Merge-KitJsonText $t ([ordered]@{ 'workbench.startupEditor' = 'none'; 'terminal.integrated.fontFamily' = 'A Font' })
        $o | Should -BeLike "// mine`r`n{`r`n    // the size`r`n    `"editor.fontSize`": 15, /* big */`r`n    `"workbench.startupEditor`": `"none`",`r`n    `"terminal.integrated.fontFamily`": `"A Font`"`r`n}`r`n"
        (Merge-KitJsonText $o ([ordered]@{ 'workbench.startupEditor' = 'none'; 'terminal.integrated.fontFamily' = 'A Font' })) | Should -BeExactly $o
    }
    It 'adds after a last value that has a comment behind it and no comma' {
        $o = Merge-KitJsonText "{`n    `"a`": 1, // one`n    `"b`": 2 // two`n}`n" ([ordered]@{ c = 3 })
        $o | Should -BeExactly "{`n    `"a`": 1, // one`n    `"b`": 2, // two`n    `"c`": 3`n}`n"
    }
    It 'changes a last value and leaves the comment behind it' {
        Merge-KitJsonText "{`n    `"b`": 2 // two`n}`n" ([ordered]@{ b = 3 }) | Should -BeExactly "{`n    `"b`": 3 // two`n}`n"
    }
    It 'refuses a file that isn''t a JSON object' {
        { Merge-KitJsonText '{ "a": ' ([ordered]@{ b = 1 }) } | Should -Throw "it isn't JSON*"
        { Merge-KitJsonText '[1]' ([ordered]@{ b = 1 }) } | Should -Throw 'it is no JSON object'
    }
}

Describe 'VS Code''s two files, applied' {
    BeforeAll {
        function script:Apply([string]$Home_, [string]$Desktop = 'true') {
            $cfg = Join-Path $script:tmp "$([guid]::NewGuid()).toml"
            (Get-Content (Join-Path $PSScriptRoot 'fixtures/data/homelab.toml')) -replace '^\s*desktop\s*=.*', "    desktop = $Desktop" -replace '^\s*skip\s*=.*', '    skip = ["packages", "powershell"]' | Set-Content $cfg
            $saved = @{ HOME = $env:HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME; USERPROFILE = $env:USERPROFILE }
            try {
                $env:HOME = $Home_; $env:XDG_CONFIG_HOME = $null
                if ($IsWindows) { $env:USERPROFILE = $Home_ }
                $out = & $script:cz --source $script:root --destination $Home_ --config $cfg --persistent-state "$Home_.state" --cache "$Home_.cache" --no-tty apply 2>&1
                [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
            } finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
        }
        function script:UserDir([string]$Home_) {
            if ($IsWindows) { Join-Path $Home_ 'AppData/Roaming/Code/User' } else { Join-Path $Home_ '.config/Code/User' }
        }
    }
    It 'writes keybindings.json (this system''s keys) and merges settings.json' {
        if (-not $script:cz) { Set-ItResult -Skipped -Because 'no chezmoi here'; return }
        $h = NewDir; $u = UserDir $h; New-Item -ItemType Directory -Force $u | Out-Null
        Set-Content (Join-Path $u 'settings.json') "// mine`n{`n    `"editor.fontSize`": 15, // big`n}"
        $r = Apply $h
        $r.Code | Should -Be 0 -Because $r.Out
        $kb = Get-Content -Raw (Join-Path $u 'keybindings.json')
        $kb | Should -Match '^// Generated by kitx keys render from keys/vscode.json'
        ($kb | ConvertFrom-Json)[0].key | Should -Be 'shift+enter'
        $s = Get-Content -Raw (Join-Path $u 'settings.json')
        $s | Should -Match '"editor.fontSize": 15, // big'
        $s | Should -Match '"terminal.integrated.fontFamily": "JetBrainsMono Nerd Font Mono"'
        $s | Should -Match "`"editor.fontFamily`": `"'JetBrainsMono Nerd Font Mono', monospace`""
    }
    It 'gives Remote-SSH the list''s workspace extensions to install on every host' {
        if (-not $script:cz) { Set-ItResult -Skipped -Because 'no chezmoi here'; return }
        $h = NewDir
        $r = Apply $h
        $r.Code | Should -Be 0 -Because $r.Out
        $s = Get-Content -Raw (Join-Path (UserDir $h) 'settings.json') | ConvertFrom-Json -AsHashtable
        $want = @((Get-Content -Raw (Join-Path $script:root 'packages/vscode-extensions.json') | ConvertFrom-Json).extensions |
            Where-Object where -EQ 'workspace' | ForEach-Object id)
        $want.Count | Should -BeGreaterThan 0
        @($s['remote.SSH.defaultExtensions']) | Should -Be $want
        @($s['remote.SSH.defaultExtensions']) | Should -Not -Contain 'ms-vscode-remote.remote-ssh'
    }
    It 'keeps a keybindings.json of one''s own beside it first' {
        if (-not $script:cz) { Set-ItResult -Skipped -Because 'no chezmoi here'; return }
        $h = NewDir; $u = UserDir $h; New-Item -ItemType Directory -Force $u | Out-Null
        Set-Content (Join-Path $u 'keybindings.json') '[ { "key": "ctrl+q", "command": "mine" } ]'
        $r = Apply $h
        $r.Code | Should -Be 0 -Because $r.Out
        $r.Out | Should -Match "VS Code's keybindings.json had keys of its own: kept as .*keybindings.json.wiscokit-\d{8}T\d{6}Z.bak"
        @(Get-ChildItem $u -Filter 'keybindings.json.wiscokit-*.bak').Count | Should -Be 1
    }
    It 'leaves a settings.json that isn''t JSON as it is, with a line, and stops' {
        if (-not $script:cz) { Set-ItResult -Skipped -Because 'no chezmoi here'; return }
        $h = NewDir; $u = UserDir $h; New-Item -ItemType Directory -Force $u | Out-Null
        $bad = "{ `"editor.fontSize`": 15 `"oops`" }"
        [IO.File]::WriteAllText((Join-Path $u 'settings.json'), $bad)
        $r = Apply $h
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "kitx: merge settings.json: .*settings.json: it isn't JSON"
        Get-Content -Raw (Join-Path $u 'settings.json') | Should -BeExactly $bad
    }
    It 'writes neither with desktop off' {
        if (-not $script:cz) { Set-ItResult -Skipped -Because 'no chezmoi here'; return }
        $h = NewDir
        (Apply $h 'false').Code | Should -Be 0
        UserDir $h | Should -Not -Exist
    }
}
