# LeopardWM in the kit (docs/leopardwm.md): the key `leopardwm` per profile (homelab on, default off and open to
# "on", work fixed off), the chords as LeopardWM writes them, and the config made from the data: the [hotkeys] from
# keys/leopardwm.json, the window rules, work's added only with profile work.
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
    Import-Module (Join-Path $script:root 'tools/kitx/Keys.psm1') -Force
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "lwm-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null

    function script:Config([string]$Fixture, [string[]]$Add = @()) {
        $lines = Get-Content (Join-Path $PSScriptRoot "fixtures/data/$Fixture.toml")
        $out = foreach ($l in $lines) { $l; if ($l -eq '[data.kit]') { $Add } }
        $f = Join-Path $script:tmp "$([guid]::NewGuid()).toml"
        Set-Content -LiteralPath $f -Value $out
        $f
    }
    function script:Template([string]$Cfg, [string]$Text) {
        $out = & $script:cz --source $script:root --config $Cfg --no-tty execute-template $Text 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
    function script:KitData([string]$Cfg) { Template $Cfg '{{ includeTemplate "check-data" . }}' }
    function script:LwmConfig([string]$Cfg) {
        $f = Join-Path $script:root 'home/AppData/Roaming/leopardwm/config/config.toml.tmpl'
        $out = & $script:cz --source $script:root --config $Cfg --no-tty execute-template --file $f 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'the key leopardwm' {
    It '<p>: <want>' -ForEach @(
        @{ p = 'homelab'; want = 'on' }, @{ p = 'default'; want = 'off' }, @{ p = 'work'; want = 'off' }, @{ p = 'own-name'; want = 'off' }
    ) {
        $r = KitData (Config $p)
        $r.Code | Should -Be 0
        ($r.Out | ConvertFrom-Json).leopardwm | Should -Be $want
    }
    It 'default takes "on" written in the file; homelab "off"' {
        ((KitData (Config 'default' 'leopardwm = "on"')).Out | ConvertFrom-Json).leopardwm | Should -Be 'on'
        ((KitData (Config 'homelab' 'leopardwm = "off"')).Out | ConvertFrom-Json).leopardwm | Should -Be 'off'
    }
    It 'work refuses "on": nothing goes to a work machine until the profile says so' {
        $r = KitData (Config 'work' 'leopardwm = "on"')
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "leopardwm can't be 'on' with profile 'work'"
    }
    It 'a value that is no choice stops' {
        $r = KitData (Config 'homelab' 'leopardwm = "maybe"')
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "leopardwm can't be 'maybe'"
    }
}

Describe 'LeopardWM''s chords' {
    It '<k> is <want>' -ForEach @(
        @{ k = 'Ctrl+Alt+h'; want = 'Ctrl+Alt+H' }, @{ k = 'Alt+Shift+Ctrl+Left'; want = 'Ctrl+Alt+Shift+Left' }
        @{ k = 'Ctrl+Alt+-'; want = 'Ctrl+Alt+Minus' }, @{ k = 'Ctrl+Win+Esc'; want = 'Ctrl+Win+Escape' }
        @{ k = 'Ctrl+Alt+Shift+PageUp'; want = 'Ctrl+Alt+Shift+PageUp' }, @{ k = 'Ctrl+Alt+['; want = 'Ctrl+Alt+Bracket_Left' }
    ) { ConvertTo-KitChord $k leopardwm | Should -BeExactly $want }
    It 'refuses <k>' -ForEach @(@{ k = 'Leader h' }, @{ k = 'Ctrl+K Ctrl+S' }, @{ k = 'Ctrl+Alt+_' }, @{ k = 'Ctrl+Alt+Plus' }) {
        { ConvertTo-KitChord $k leopardwm } | Should -Throw
    }
}

Describe 'the config made from the data' {
    It 'holds every bound key of keys/leopardwm.json once (homelab)' {
        $r = LwmConfig (Config 'homelab')
        $r.Code | Should -Be 0
        $d = Get-Content -Raw (Join-Path $script:root 'keys/leopardwm.json') | ConvertFrom-Json
        $bound = @($d.entries | Where-Object { $_.PSObject.Properties.Name -contains 'bind' })
        foreach ($e in $bound) { $r.Out | Should -Match ([regex]::Escape("`"$(ConvertTo-KitChord $e.keys leopardwm)`" = `"$($e.bind.action)`"")) }
        @($r.Out -split "`n" | Where-Object { $_ -match '^"' }).Count | Should -Be $bound.Count
        $r.Out | Should -Match '(?m)^\[hotkeys\]$'
    }
    It 'leaves the plain console alone by its class, the one rule every profile has (<_>)' -ForEach 'homelab', 'default', 'work' {
        $r = LwmConfig (Config $_)
        $r.Code | Should -Be 0
        $r.Out | Should -Match '(?m)^\[\[window_rules\]\]\naction = "ignore"\nmatch_class = "\^ConsoleWindowClass\$"$'
        @([regex]::Matches($r.Out, '(?m)^\[\[window_rules\]\]$')).Count | Should -Be $(if ($_ -eq 'work') { 2 } else { 1 })
    }
    It 'lets a lone column fill the screen and opens new ones at half (<_>)' -ForEach 'homelab', 'work' {
        $r = LwmConfig (Config $_)
        $r.Code | Should -Be 0
        $r.Out | Should -Match '(?m)^\[layout\]\ndefault_width_preset = 2\nsingle_column_full_width = true\nwidth_presets = \[0\.333,0\.5,0\.667\]\n\n\[hotkeys\]$'
    }
    It 'has the wheel walk the workspaces, the empty ones passed over (<_>)' -ForEach 'homelab', 'work' {
        $r = LwmConfig (Config $_)
        $r.Code | Should -Be 0
        $r.Out | Should -Match '(?m)^\[behavior\]\nskip_empty_workspaces = true$'
        $r.Out | Should -Match '(?m)^\[gestures\]\nscroll_down = "workspace_next"\nscroll_up = "workspace_prev"$'
    }
    It 'leaves the number keys to LeopardWM''s defaults: none of the kit''s chords or actions takes one' {
        $r = LwmConfig (Config 'homelab')
        $r.Out | Should -Not -Match '(?m)^"Ctrl\+Alt\+(Shift\+)?[1-9]"'
        $r.Out | Should -Not -Match 'switch_workspace_|move_to_workspace_[1-9]|(?m)^disabled'
    }
    It 'adds work''s window rules with profile work only' {
        $r = LwmConfig (Config 'work')
        $r.Code | Should -Be 0
        $r.Out | Should -Match '(?m)^\[\[window_rules\]\]\naction = "ignore"\nmatch_executable = "mstsc.exe"$'
    }
    It 'the rendered hotkeys are the data''s (kitx keys render is current)' {
        @(Export-KitKeys -Dry) | Should -Not -Contain 'home/.chezmoitemplates/leopardwm-hotkeys.toml'
    }
}
