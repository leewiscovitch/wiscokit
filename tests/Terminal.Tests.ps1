# The terminals: WezTerm's config (loaded by WezTerm itself where it is on the PATH or in KIT_WEZTERM, else checked
# by luac -p, else skipped), Windows Terminal's fragment (rendered on any system), `kitx wt-actions` on a copy of a
# fresh settings.json, and `desktop = false` leaving both out.
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:kitx = Join-Path $script:root 'tools/kitx.ps1'
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "terminal-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null
    $script:wez = if ($env:KIT_WEZTERM) { $env:KIT_WEZTERM } else { (Get-Command wezterm -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
    $script:luac = (Get-Command luac, luac5.4, luac5.3 -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    $script:schemes = (Get-Content -Raw (Join-Path $script:root 'home/.chezmoidata/schemes.json') | ConvertFrom-Json).kit_schemes
    $script:defaults = (Get-Content -Raw (Join-Path $script:root 'home/.chezmoidata/profiles.json') | ConvertFrom-Json).kit_defaults

    function script:Config([string[]]$Add = @(), [string[]]$Drop = @()) {
        # homelab's data (desktop on), lines dropped by key or added under [data.kit]. The profiles' script is
        # skipped too: it asks each PowerShell for $PROFILE, which a throwaway home on Windows has none of
        # (Shell.Tests covers it).
        $lines = Get-Content (Join-Path $PSScriptRoot 'fixtures/data/homelab.toml') |
            ForEach-Object { if ($_ -match '^\s*skip\s*=') { '    skip = ["packages", "powershell"]' } else { $_ } }
        $lines = $lines | Where-Object { $l = $_; -not ($Drop | Where-Object { $l -match "^\s*$_\s*=" }) }
        $out = foreach ($l in $lines) { $l; if ($l -eq '[data.kit]') { $Add } }
        $f = Join-Path $script:tmp "$([guid]::NewGuid()).toml"
        Set-Content -LiteralPath $f -Value $out
        $f
    }
    function script:Cz([string]$Cfg, [string[]]$A, [string]$Home_ = (Join-Path $script:tmp 'none')) {
        $saved = @{ HOME = $env:HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME; USERPROFILE = $env:USERPROFILE }
        try {
            $env:HOME = $Home_; $env:XDG_CONFIG_HOME = Join-Path $Home_ '.config'
            if ($IsWindows) { $env:USERPROFILE = $Home_ }
            $all = @('--source', $script:root, '--destination', $Home_, '--config', $Cfg,
                '--persistent-state', "$Home_.state", '--cache', "$Home_.cache", '--no-tty') + $A
            $out = & $script:cz @all 2>&1
            [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
        } finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
    }
    function script:NewHome {
        $h = Join-Path $script:tmp ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory $h | Out-Null
        $h
    }
    function script:Render([string]$Template, [string]$Cfg) {
        $t = Join-Path $script:root $Template
        Cz $Cfg @('execute-template', '--file', $t)
    }
    function script:ShowKeys([string]$Home_) {
        # WezTerm reads the home's ~/.config/wezterm (only there is `require 'keys'` found). show-keys exits 0 even
        # when the config fails and falls back to the defaults, so the tests look for the leader line.
        $saved = @{ HOME = $env:HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME; USERPROFILE = $env:USERPROFILE; WEZTERM_CONFIG_FILE = $env:WEZTERM_CONFIG_FILE }
        try {
            $env:HOME = $Home_; $env:XDG_CONFIG_HOME = Join-Path $Home_ '.config'; $env:WEZTERM_CONFIG_FILE = $null
            if ($IsWindows) { $env:USERPROFILE = $Home_ }
            $out = & $script:wez show-keys 2>&1
            [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
        } finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
    }
    function script:Kitx([string[]]$A) {
        $out = & pwsh -NoProfile -File $script:kitx @A 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
    function script:Hash([string]$Path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash }
    function script:NewSettings([string]$Fixture = 'settings.json') {
        $d = Join-Path $script:tmp ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory $d | Out-Null
        $f = Join-Path $d 'settings.json'
        Copy-Item (Join-Path $PSScriptRoot "fixtures/terminal/$Fixture") $f
        $f
    }

    # The design's bindings after the leader, as show-keys prints them.
    $script:bindings = @(
        @{ Mods = 'SHIFT \| LEADER'; Key = '\|'; Action = 'SplitHorizontal' }
        @{ Mods = 'LEADER'; Key = '-'; Action = 'SplitVertical' }
        @{ Mods = 'LEADER'; Key = 'h'; Action = 'ActivatePaneDirection\(Left\)' }
        @{ Mods = 'LEADER'; Key = 'j'; Action = 'ActivatePaneDirection\(Down\)' }
        @{ Mods = 'LEADER'; Key = 'k'; Action = 'ActivatePaneDirection\(Up\)' }
        @{ Mods = 'LEADER'; Key = 'l'; Action = 'ActivatePaneDirection\(Right\)' }
        @{ Mods = 'LEADER'; Key = 'LeftArrow'; Action = 'ActivatePaneDirection\(Left\)' }
        @{ Mods = 'LEADER'; Key = 'DownArrow'; Action = 'ActivatePaneDirection\(Down\)' }
        @{ Mods = 'LEADER'; Key = 'UpArrow'; Action = 'ActivatePaneDirection\(Up\)' }
        @{ Mods = 'LEADER'; Key = 'RightArrow'; Action = 'ActivatePaneDirection\(Right\)' }
        @{ Mods = 'LEADER'; Key = 'z'; Action = 'TogglePaneZoomState' }
        @{ Mods = 'LEADER'; Key = 'x'; Action = 'CloseCurrentPane' }
        @{ Mods = 'LEADER'; Key = 'c'; Action = 'SpawnTab' }
        @{ Mods = 'LEADER'; Key = 'n'; Action = 'ActivateTabRelative\(1\)' }
        @{ Mods = 'LEADER'; Key = 'p'; Action = 'ActivateTabRelative\(-1\)' }
        @{ Mods = 'LEADER'; Key = '\['; Action = 'ActivateCopyMode' }
        @{ Mods = 'LEADER'; Key = 'Space(?: \(Physical\))?'; Action = 'ShowLauncher' }
        @{ Mods = 'CTRL \| LEADER'; Key = 'a'; Action = 'SendKey' }
    ) + @(1..9 | ForEach-Object { @{ Mods = 'LEADER'; Key = "$_"; Action = "ActivateTab\($($_ - 1)\)" } })
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'WezTerm' {
    BeforeAll {
        $script:wh = NewHome
        $script:applied = Cz (Config) @('apply') $script:wh
        $script:wdir = Join-Path $script:wh '.config/wezterm'
    }
    It 'is applied with desktop on: wezterm.lua and keys.lua' {
        $script:applied.Code | Should -Be 0
        Join-Path $script:wdir 'wezterm.lua' | Should -Exist
        Join-Path $script:wdir 'keys.lua' | Should -Exist
        (Get-Content (Join-Path $script:wdir 'wezterm.lua') -First 1) | Should -Match '^-- Generated by chezmoi from the kit'
    }
    It 'has the font and the scheme of the data' {
        $t = Get-Content -Raw (Join-Path $script:wdir 'wezterm.lua')
        $t | Should -Match ([regex]::Escape("wezterm.font('$($script:defaults.terminal_font)')"))
        $t | Should -Match ([regex]::Escape("config.color_scheme = '$($script:defaults.scheme)'"))
        $t | Should -Match ([regex]::Escape($script:schemes.($script:defaults.scheme).background))
    }
    It 'loads in WezTerm, with the leader Ctrl+a for 1.5 s and every binding of the design' {
        if (-not $script:wez) { Set-ItResult -Skipped -Because 'no WezTerm here (KIT_WEZTERM or the PATH)'; return }
        $r = ShowKeys $script:wh
        $r.Code | Should -Be 0
        $r.Out | Should -Match "Leader: (Char\('a'\) CTRL|CTRL Char\('a'\)) 1\.5s"
        foreach ($b in $script:bindings) {
            $r.Out | Should -Match "(?m)^\s*$($b.Mods)\s+$($b.Key)\s+->\s+$($b.Action)" -Because "$($b.Mods) $($b.Key)"
        }
    }
    It 'loads with a site.lua: a function gets the config, a table goes into the launcher' {
        if (-not $script:wez) { Set-ItResult -Skipped -Because 'no WezTerm here'; return }
        $site = Join-Path $script:wdir 'site.lua'
        try {
            Set-Content $site "return function(config) table.insert(config.keys, { key = 'q', mods = 'LEADER', action = require('wezterm').action.QuitApplication }) end"
            $r = ShowKeys $script:wh
            $r.Out | Should -Match "(?m)^\s*LEADER\s+q\s+->\s+QuitApplication"
            Set-Content $site "return { { label = 'a host', args = { 'ssh', 'example' } } }"
            (ShowKeys $script:wh).Out | Should -Match "Leader: (Char\('a'\) CTRL|CTRL Char\('a'\)) 1\.5s"
        } finally { Remove-Item -Force $site -ErrorAction SilentlyContinue }
    }
    It 'still loads, with its own keys, when site.lua is broken' {
        if (-not $script:wez) { Set-ItResult -Skipped -Because 'no WezTerm here'; return }
        $site = Join-Path $script:wdir 'site.lua'
        try {
            Set-Content $site 'return {'
            (ShowKeys $script:wh).Out | Should -Match "Leader: (Char\('a'\) CTRL|CTRL Char\('a'\)) 1\.5s"
        } finally { Remove-Item -Force $site -ErrorAction SilentlyContinue }
    }
    It 'parses (luac -p) where WezTerm is not' {
        if ($script:wez) { Set-ItResult -Skipped -Because 'WezTerm itself loaded it'; return }
        if (-not $script:luac) { Set-ItResult -Skipped -Because 'neither WezTerm nor luac here'; return }
        & $script:luac -p (Join-Path $script:wdir 'wezterm.lua') (Join-Path $script:wdir 'keys.lua')
        $LASTEXITCODE | Should -Be 0
    }
}

Describe "Windows Terminal's fragment" {
    BeforeAll {
        $script:fragment = 'home/AppData/Local/Microsoft/Windows Terminal/Fragments/wiscokit/kit.json.tmpl'
        $script:four = @('PowerShell 7', 'PowerShell 7 (Admin)', 'Windows PowerShell 5.1', 'Windows PowerShell 5.1 (Admin)')
    }
    It 'is JSON with one scheme and the four profiles, the data''s font and scheme on each (<_>)' -ForEach @('default', 'One Half Dark') {
        $add = if ($_ -eq 'default') { @() } else { @("scheme = `"$_`"", 'terminal_font = "Cascadia Mono"') }
        $r = Render $script:fragment (Config -Add $add)
        $r.Code | Should -Be 0
        $j = $r.Out | ConvertFrom-Json
        $scheme = if ($_ -eq 'default') { $script:defaults.scheme } else { $_ }
        $font = if ($_ -eq 'default') { $script:defaults.terminal_font } else { 'Cascadia Mono' }
        @($j.schemes).Count | Should -Be 1
        $j.schemes[0].name | Should -Be $scheme
        $j.schemes[0].background | Should -Be $script:schemes.$scheme.background
        @($j.profiles).name | Should -Be $script:four
        foreach ($p in $j.profiles) {
            $p.colorScheme | Should -Be $scheme
            $p.font.face | Should -Be $font
            $p.guid | Should -Match '^\{[0-9a-f-]{36}\}$'
        }
        @($j.profiles.guid | Select-Object -Unique).Count | Should -Be 4
    }
    It 'starts pwsh from the PATH (the Store''s or the MSI''s) and 5.1 by its path; only the admin ones elevate, in a colour' {
        $j = (Render $script:fragment (Config)).Out | ConvertFrom-Json
        foreach ($p in $j.profiles) {
            $want = if ($p.name -match '^PowerShell 7') { 'pwsh.exe -NoLogo' } else { '%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe' }
            $p.commandline | Should -Be $want
            $names = $p.PSObject.Properties.Name
            if ($p.name -match '\(Admin\)$') { $p.elevate | Should -BeTrue; $p.tabColor | Should -Match '^#[0-9A-F]{6}$' }
            else { $names | Should -Not -Contain 'elevate'; $names | Should -Not -Contain 'tabColor' }
        }
    }
    It 'has only "PowerShell (kit)" with terminal_profiles off' {
        $r = Render $script:fragment (Config -Add 'terminal_profiles = "off"')
        $r.Code | Should -Be 0
        $j = $r.Out | ConvertFrom-Json
        @($j.profiles).Count | Should -Be 1
        $j.profiles[0].name | Should -Be 'PowerShell (kit)'
        $j.profiles[0].guid | Should -Be '{b676e4d1-5a8c-530b-b43e-20a3bcd90ac3}'
    }
    It 'refuses another value of terminal_profiles' {
        $r = Render $script:fragment (Config -Add 'terminal_profiles = "maybe"')
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "terminal_profiles can't be 'maybe'"
    }
    It 'is on in every profile of the kit (<_>)' -ForEach 'default', 'work', 'homelab', 'own-name' {
        $r = Cz (Join-Path $PSScriptRoot "fixtures/data/$_.toml") @('execute-template', '{{ includeTemplate "check-data" . }}')
        ($r.Out | ConvertFrom-Json).terminal_profiles | Should -Be 'on'
    }
    It 'refuses a scheme the kit has not, naming the ones it has' {
        $r = Render 'home/dot_config/wezterm/wezterm.lua.tmpl' (Config -Add 'scheme = "Nope"')
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "scheme can't be 'Nope' \(the kit's: Campbell, One Half Dark, VSCode Dark Modern\)"
    }
}

Describe 'desktop = false' {
    It 'leaves both terminals'' files out' {
        $r = Cz (Config -Add 'desktop = false' -Drop 'desktop') @('managed', '--include', 'files')
        $r.Code | Should -Be 0
        $r.Out | Should -Not -Match 'wezterm'
        $r.Out | Should -Not -Match 'Windows Terminal'
    }
    It 'has the fragment on Windows only, WezTerm on both' {
        $r = Cz (Config) @('managed', '--include', 'files')
        $r.Out | Should -Match '\.config[/\\]wezterm[/\\]wezterm\.lua'
        if ($IsWindows) { $r.Out | Should -Match 'Windows Terminal[/\\]Fragments[/\\]wiscokit[/\\]kit\.json' }
        else { $r.Out | Should -Not -Match 'Windows Terminal' }
    }
}

Describe 'kitx wt-actions' {
    It 'adds Shift+Enter once, keeps the comment and the line ends, leaves a backup' {
        $f = NewSettings; $before = Hash $f
        $r = Kitx 'wt-actions', '--path', $f
        $r.Code | Should -Be 0
        $t = Get-Content -Raw $f
        $t | Should -Match '// my own note: keep it'
        $t | Should -Not -Match "[^\r]`n"
        $j = $t | ConvertFrom-Json
        $a = @($j.actions | Where-Object id -EQ 'User.wiscokit.newline')
        $a.Count | Should -Be 1
        $a[0].command.action | Should -Be 'sendInput'
        $a[0].command.input | Should -Be "`e`r"
        @($j.keybindings | Where-Object { $_.id -eq 'User.wiscokit.newline' -and $_.keys -eq 'shift+enter' }).Count | Should -Be 1
        @($j.keybindings).Count | Should -Be 4
        $bak = @(Get-ChildItem (Split-Path $f) -Filter 'settings.json.wiscokit-*.bak')
        $bak.Count | Should -Be 1
        Hash $bak[0].FullName | Should -Be $before
        $after = Hash $f
        $r2 = Kitx 'wt-actions', '--path', $f
        $r2.Code | Should -Be 0
        $r2.Out | Should -Match 'nothing to change'
        Hash $f | Should -Be $after
        @(Get-ChildItem (Split-Path $f) -Filter 'settings.json.wiscokit-*.bak').Count | Should -Be 1
    }
    It '--dry writes nothing and says what it would add' {
        $f = NewSettings; $before = Hash $f
        $r = Kitx 'wt-actions', '--dry', '--path', $f
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'would add'
        Hash $f | Should -Be $before
        @(Get-ChildItem (Split-Path $f) -Filter '*.bak').Count | Should -Be 0
    }
    It '--remove takes out what it added and nothing else' {
        $f = NewSettings
        $orig = Get-Content -Raw $f | ConvertFrom-Json | ConvertTo-Json -Depth 10
        (Kitx 'wt-actions', '--path', $f).Code | Should -Be 0
        $r = Kitx 'wt-actions', '--remove', '--path', $f
        $r.Code | Should -Be 0
        (Get-Content -Raw $f | ConvertFrom-Json | ConvertTo-Json -Depth 10) | Should -Be $orig
        Get-Content -Raw $f | Should -Match '// my own note: keep it'
    }
    It 'adds the lists when the file has none' {
        $f = NewSettings
        Set-Content -LiteralPath $f -Value "{`n    // only a comment`n    `"copyOnSelect`": false`n}"
        (Kitx 'wt-actions', '--path', $f).Code | Should -Be 0
        $j = Get-Content -Raw $f | ConvertFrom-Json
        @($j.actions).Count | Should -Be 1
        @($j.keybindings).Count | Should -Be 1
        $j.copyOnSelect | Should -BeFalse
    }
    It 'stops when Shift+Enter is bound to something else' {
        $f = NewSettings; $before = Hash $f
        $t = (Get-Content -Raw $f).Replace('"keys": "alt+shift+d"', '"keys": "shift+enter"')
        [IO.File]::WriteAllText($f, $t); $before = Hash $f
        $r = Kitx 'wt-actions', '--path', $f
        $r.Code | Should -Be 1
        $r.Out | Should -Match "kitx: add shift\+enter to windows terminal: shift\+enter is bound to Terminal\.DuplicatePaneAuto"
        Hash $f | Should -Be $before
    }
    It 'stops with a line when there is no settings file' {
        $r = Kitx 'wt-actions', '--path', (Join-Path $script:tmp 'none/settings.json')
        $r.Code | Should -Be 1
        $r.Out | Should -Match "kitx: read windows terminal's settings: no file "
    }
}

Describe 'kitx wt-profiles' {
    BeforeAll {
        $script:ps7 = '{691eef72-9b6e-53a0-9b57-c16dedf5f4e7}'
        $script:wps = '{61c54bbd-c2c6-5271-96e7-009a87ff44bf}'
        $script:visible = { param($J) @($J.profiles.list | Where-Object { -not ($_.PSObject.Properties['hidden'] -and $_.hidden) }).name }
        $script:want = @('PowerShell 7', 'PowerShell 7 (Admin)', 'Windows PowerShell 5.1', 'Windows PowerShell 5.1 (Admin)', 'Ubuntu', 'Build environment')
        function script:Json([string]$Path) { Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json }
        function script:Bak([string]$Path) { @(Get-ChildItem (Split-Path $Path) -Filter 'settings.json.wiscokit-*.bak') }
        function script:Record([string]$Path) { "$Path.wiscokit-profiles.json" }
    }
    It 'puts the four first, PowerShell 7 the default; hides the other plain PowerShells, no other profile' {
        $f = NewSettings 'settings-own.json'; $before = Hash $f
        $r = Kitx 'wt-profiles', '--path', $f
        $r.Code | Should -Be 0 -Because $r.Out
        $j = Json $f
        $j.defaultProfile | Should -Be $script:ps7
        & $script:visible $j | Should -Be $script:want
        @($j.profiles.list).Count | Should -Be 11
        $j.profiles.list[0].source | Should -Be 'wiscokit'
        @(Bak $f).Count | Should -Be 1
        Hash (Bak $f)[0].FullName | Should -Be $before
    }
    It 'keeps the comments, the line ends and every other key' {
        $f = NewSettings 'settings-own.json'
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        $t = Get-Content -Raw $f
        foreach ($c in '// my own note: keep it', '// the old one', "// the list's own note", '// no hidden key, made by hand', '// a trailing comma follows') { $t | Should -Match ([regex]::Escape($c)) }
        $t | Should -Not -Match "[^\r]`n"
        $j = $t | ConvertFrom-Json
        @($j.keybindings).Count | Should -Be 1
        $admin = $j.profiles.list | Where-Object guid -EQ '{11111111-1111-4111-8111-111111111111}'
        $admin.font.size | Should -Be 12
        $admin.elevate | Should -BeTrue
    }
    It 'a second run changes nothing and leaves no second backup' {
        $f = NewSettings 'settings-own.json'
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        $after = Hash $f; $rec = Hash (Record $f)
        $r = Kitx 'wt-profiles', '--path', $f
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'nothing to change'
        Hash $f | Should -Be $after
        Hash (Record $f) | Should -Be $rec
        @(Bak $f).Count | Should -Be 1
    }
    It '--dry says each change and writes nothing' {
        $f = NewSettings 'settings-own.json'; $before = Hash $f
        $r = Kitx 'wt-profiles', '--dry', '--path', $f
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'would add PowerShell 7 \(Admin\)'
        $r.Out | Should -Match 'would hide Windows PowerShell \(Admin\)'
        $r.Out | Should -Match 'would make PowerShell 7 the default'
        Hash $f | Should -Be $before
        @(Get-ChildItem (Split-Path $f)).Count | Should -Be 1
    }
    It '--remove shows again what it hid, puts the default back and takes its four out' {
        $f = NewSettings 'settings-own.json'; $was = Json $f
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        $r = Kitx 'wt-profiles', '--remove', '--path', $f
        $r.Code | Should -Be 0 -Because $r.Out
        $j = Json $f
        $j.defaultProfile | Should -Be $was.defaultProfile
        & $script:visible $j | Should -Be (& $script:visible $was)
        @($j.profiles.list).name | Should -Be @($was.profiles.list).name
        Record $f | Should -Not -Exist
        (Kitx 'wt-profiles', '--remove', '--path', $f).Out | Should -Match 'nothing to change'
    }
    It '--remove leaves a default the user chose since' {
        $f = NewSettings 'settings-own.json'
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        [IO.File]::WriteAllText($f, [IO.File]::ReadAllText($f).Replace("`"defaultProfile`": `"$script:ps7`"", '"defaultProfile": "Ubuntu"'))
        (Kitx 'wt-profiles', '--remove', '--path', $f).Code | Should -Be 0
        (Json $f).defaultProfile | Should -Be 'Ubuntu'
    }
    It 'a run after Windows Terminal wrote the four itself only sets the rest, and --remove still finds the first default' {
        $f = NewSettings 'settings-own.json'
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        [IO.File]::WriteAllText($f, [IO.File]::ReadAllText($f).Replace("`"defaultProfile`": `"$script:ps7`"", '"defaultProfile": "Ubuntu"'))
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        @((Json $f).profiles.list).Count | Should -Be 11
        (Kitx 'wt-profiles', '--remove', '--path', $f).Code | Should -Be 0
        (Json $f).defaultProfile | Should -Be $script:wps
    }
    It 'adds the generated PowerShell hidden where Windows Terminal has not listed it yet' {
        $f = NewSettings
        $j = Json $f; $j.profiles.list = @($j.profiles.list | Where-Object name -NE 'PowerShell')
        [IO.File]::WriteAllText($f, ($j | ConvertTo-Json -Depth 10))
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        $p = (Json $f).profiles.list | Where-Object guid -EQ '{574e775e-4f2a-5b96-ac1e-a2962a402336}'
        $p.hidden | Should -BeTrue
        $p.source | Should -Be 'Windows.Terminal.PowershellCore'
    }
    It 'works on a profiles list without its object, an empty list, and one-line entries' {
        foreach ($t in '{ "profiles": [ { "guid": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}", "commandline": "powershell.exe" } ] }',
            '{ "profiles": { "list": [] } }', '{ "profiles": { "defaults": {} } }', '{ }') {
            $f = NewSettings; [IO.File]::WriteAllText($f, $t)
            $r = Kitx 'wt-profiles', '--path', $f
            $r.Code | Should -Be 0 -Because "$t $($r.Out)"
            $j = Json $f
            $list = if ($j.profiles -is [array]) { $j.profiles } else { $j.profiles.list }
            @($list | Where-Object { -not $_.hidden }).name | Should -Be @($script:want | Select-Object -First 4) -Because $t
            $j.defaultProfile | Should -Be $script:ps7
            (Kitx 'wt-profiles', '--path', $f).Out | Should -Match 'nothing to change' -Because $t
        }
    }
    It 'leaves a file that is no JSON alone, with a line' {
        $f = NewSettings; [IO.File]::WriteAllText($f, '{ "profiles": '); $before = Hash $f
        $r = Kitx 'wt-profiles', '--path', $f
        $r.Code | Should -Be 1
        $r.Out | Should -Match "kitx: read windows terminal's settings: .* is no JSON"
        Hash $f | Should -Be $before
        @(Get-ChildItem (Split-Path $f)).Count | Should -Be 1
    }
    It 'refuses an option it does not know' { (Kitx 'wt-profiles', '--nope').Code | Should -Be 2 }
    It 'the apply''s script runs it with the key on, takes it back with the key off, and is Windows'' only' {
        $t = 'home/.chezmoiscripts/run_onchange_after_wt-profiles.ps1.tmpl'
        $on = Render $t (Config); $off = Render $t (Config -Add 'terminal_profiles = "off"')
        $on.Code | Should -Be 0; $off.Code | Should -Be 0
        if (-not $IsWindows) { $on.Out.Trim() | Should -BeNullOrEmpty; return }
        $on.Out | Should -Match '(?m)^Invoke-KitWtProfile$'
        $off.Out | Should -Match '(?m)^Invoke-KitWtProfile -Remove$'
        (Render $t (Config -Add 'desktop = false' -Drop 'desktop')).Out.Trim() | Should -BeNullOrEmpty
    }
}

Describe 'the doctor''s row for the terminal''s profiles' {
    BeforeAll { Import-Module (Join-Path $script:root 'tools/kitx/Wt.psm1') -Force }
    It 'off by the key; ok after a run; warn before it and when it was changed since' {
        $f = NewSettings 'settings-own.json'
        (Get-KitWtProfileRow -Data @{ terminal_profiles = 'off' } -Path $f).State | Should -Be 'off'
        $on = @{ terminal_profiles = 'on'; desktop = $true }
        $r = Get-KitWtProfileRow -Data $on -Path $f
        $r.State | Should -Be 'warn'; $r.Detail | Should -Match 'kitx wt-profiles'
        (Kitx 'wt-profiles', '--path', $f).Code | Should -Be 0
        (Get-KitWtProfileRow -Data $on -Path $f).State | Should -Be 'ok'
        (Get-KitWtProfileRow -Data $on -Path (Join-Path $script:tmp 'none.json')).State | Should -Be 'off'
        [IO.File]::WriteAllText($f, '{')
        (Get-KitWtProfileRow -Data $on -Path $f).State | Should -Be 'warn'
    }
}
