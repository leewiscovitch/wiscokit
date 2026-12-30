# The plain console as Windows' default terminal (docs/leopardwm.md "Script windows"): the key `plain_console`, the
# apply's script (in force only with LeopardWM on and installed, else taken back), and `kitx console` on a registry
# key of the test's own, never on the user's.
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
    Import-Module (Join-Path $script:root 'tools/kitx/Console.psm1') -Force
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "console-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null
    $script:plain = '{B23D10C0-E52E-411E-9D5B-C09FDF709C7D}'
    $script:wtc = '{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}'
    $script:wtt = '{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}'

    function script:Config([string]$Fixture, [string[]]$Add = @()) {
        $lines = Get-Content (Join-Path $PSScriptRoot "fixtures/data/$Fixture.toml")
        $out = foreach ($l in $lines) { $l; if ($l -eq '[data.kit]') { $Add } }
        $f = Join-Path $script:tmp "$([guid]::NewGuid()).toml"
        Set-Content -LiteralPath $f -Value $out
        $f
    }
    function script:Cz([string]$Cfg, [string[]]$A) {
        $out = & $script:cz --source $script:root --config $Cfg --no-tty execute-template @A 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'the key plain_console' {
    It 'is on by default (<_>)' -ForEach 'homelab', 'default', 'work', 'own-name' {
        ((Cz (Config $_) '{{ includeTemplate "check-data" . }}').Out | ConvertFrom-Json).plain_console | Should -Be 'on'
    }
    It 'takes "off", and stops at another value' {
        ((Cz (Config 'homelab' 'plain_console = "off"') '{{ includeTemplate "check-data" . }}').Out | ConvertFrom-Json).plain_console | Should -Be 'off'
        $r = Cz (Config 'homelab' 'plain_console = "maybe"') '{{ includeTemplate "check-data" . }}'
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "plain_console can't be 'maybe'"
    }
}

Describe 'the apply''s script' {
    BeforeAll {
        # Windows gives every new process its own ProgramFiles: a copy of the template reads the test's variable instead.
        $text = Get-Content -Raw (Join-Path $script:root 'home/.chezmoiscripts/run_onchange_after_console.ps1.tmpl')
        $text | Should -Match ([regex]::Escape('(env "ProgramFiles")'))
        $script:t = Join-Path $script:tmp 'console.ps1.tmpl'
        Set-Content -LiteralPath $script:t -Value $text.Replace('(env "ProgramFiles")', '(env "KIT_TEST_PROGRAMS")')
        $script:with = Join-Path $script:tmp 'with'; $script:none = Join-Path $script:tmp 'none'
        New-Item -ItemType Directory (Join-Path $script:with 'LeopardWM'), $script:none | Out-Null
        Set-Content (Join-Path $script:with 'LeopardWM/lwm.exe') ''
        function script:Script([string]$Programs, [string]$Cfg) {
            try { $env:KIT_TEST_PROGRAMS = $Programs; Cz $Cfg '--file', $script:t } finally { $env:KIT_TEST_PROGRAMS = $null }
        }
    }
    It 'is Windows'' only' -Skip:$IsWindows {
        $r = Script $script:with (Config 'homelab')
        $r.Code | Should -Be 0
        $r.Out.Trim() | Should -BeNullOrEmpty
    }
    It 'sets the plain console with LeopardWM on and installed' -Skip:(-not $IsWindows) {
        $r = Script $script:with (Config 'homelab')
        $r.Code | Should -Be 0 -Because $r.Out
        $r.Out | Should -Match '(?m)^Invoke-KitConsole \|'
    }
    It 'takes it back: <Name>' -Skip:(-not $IsWindows) -ForEach @(
        @{ Name = 'plain_console off'; Fixture = 'homelab'; Add = 'plain_console = "off"'; Programs = 'with' }
        @{ Name = 'leopardwm off'; Fixture = 'homelab'; Add = 'leopardwm = "off"'; Programs = 'with' }
        @{ Name = 'LeopardWM not installed'; Fixture = 'homelab'; Add = ''; Programs = 'none' }
        @{ Name = 'work'; Fixture = 'work'; Add = ''; Programs = 'with' }
    ) {
        $r = Script (Join-Path $script:tmp $Programs) (Config $Fixture $Add)
        $r.Code | Should -Be 0 -Because $r.Out
        $r.Out | Should -Match '(?m)^Invoke-KitConsole -Remove \|'
    }
}

Describe 'kitx console' {
    It 'refuses an option it does not know, and a system that is not Windows' {
        & pwsh -NoProfile -File (Join-Path $script:root 'tools/kitx.ps1') console --nope 2>&1 | Out-Null
        $LASTEXITCODE | Should -Be 2
        if ($IsWindows) { return }
        $out = & pwsh -NoProfile -File (Join-Path $script:root 'tools/kitx.ps1') console --dry 2>&1
        $LASTEXITCODE | Should -Be 2
        "$out" | Should -Match "kitx: set the default terminal: it is a Windows setting"
    }
}

Describe 'the default terminal in the registry' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:sub = "Software\wiscokit-test-$([guid]::NewGuid())"
        $script:o = @{ SubKey = "$script:sub\Console\%%Startup"; Record = "$script:sub\record" }
        function script:Put([string]$C, [string]$T) {
            $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($script:o.SubKey)
            try { $k.SetValue('DelegationConsole', $C); $k.SetValue('DelegationTerminal', $T) } finally { $k.Dispose() }
        }
        function script:Now {
            $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:o.SubKey)
            if (-not $k) { return 'none', 'none' }
            try { $k.GetValue('DelegationConsole', 'none'), $k.GetValue('DelegationTerminal', 'none') } finally { $k.Dispose() }
        }
    }
    AfterEach { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($script:sub, $false) }

    It 'sets both values, says what was there, and a second run changes nothing' {
        Put $script:wtc $script:wtt
        Invoke-KitConsole @script:o | Should -Match 'was Windows Terminal'
        Now | Should -Be $script:plain, $script:plain
        Invoke-KitConsole @script:o | Should -Match 'nothing to change'
    }
    It '-Dry writes nothing' {
        Put $script:wtc $script:wtt
        Invoke-KitConsole @script:o -Dry | Should -Match '^would '
        Now | Should -Be $script:wtc, $script:wtt
        [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:o.Record) | Should -BeNullOrEmpty
    }
    It '-Remove puts the values back, and once only' {
        Put $script:wtc $script:wtt
        Invoke-KitConsole @script:o | Out-Null
        Invoke-KitConsole @script:o -Remove | Should -Match 'Windows Terminal'
        Now | Should -Be $script:wtc, $script:wtt
        Invoke-KitConsole @script:o -Remove | Should -Match 'nothing to change'
    }
    It '-Remove takes the values out where there were none' {
        Invoke-KitConsole @script:o | Should -Match 'was not set'
        Now | Should -Be $script:plain, $script:plain
        Invoke-KitConsole @script:o -Remove | Out-Null
        Now | Should -Be 'none', 'none'
    }
    It '-Remove leaves a terminal the user chose since' {
        Put $script:wtc $script:wtt
        Invoke-KitConsole @script:o | Out-Null
        $zero = '{00000000-0000-0000-0000-000000000000}'
        Put $zero $zero
        Invoke-KitConsole @script:o -Remove | Should -Match 'chosen since'
        Now | Should -Be $zero, $zero
        [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:o.Record) | Should -BeNullOrEmpty
    }
    It 'a plain console the user had already is not the kit''s to take back' {
        Put $script:plain $script:plain
        Invoke-KitConsole @script:o | Should -Match 'nothing to change'
        Invoke-KitConsole @script:o -Remove | Should -Match 'nothing to change'
        Now | Should -Be $script:plain, $script:plain
    }
    It 'the doctor''s row: off by the keys or without the program; warn before, ok after' {
        Put $script:wtc $script:wtt
        $on = @{ leopardwm = 'on'; plain_console = 'on' }
        (Get-KitConsoleRow -Data @{ leopardwm = 'off'; plain_console = 'on' } -SubKey $script:o.SubKey -Installed $true).State | Should -Be 'off'
        (Get-KitConsoleRow -Data @{ leopardwm = 'on'; plain_console = 'off' } -SubKey $script:o.SubKey -Installed $true).State | Should -Be 'off'
        (Get-KitConsoleRow -Data $on -SubKey $script:o.SubKey -Installed $false).State | Should -Be 'off'
        $r = Get-KitConsoleRow -Data $on -SubKey $script:o.SubKey -Installed $true
        $r.State | Should -Be 'warn'; $r.Detail | Should -Match 'kitx console'
        Invoke-KitConsole @script:o | Out-Null
        (Get-KitConsoleRow -Data $on -SubKey $script:o.SubKey -Installed $true).State | Should -Be 'ok'
    }
}
