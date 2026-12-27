# chezmoi's source applied to throwaway homes, one per data fixture (tests/fixtures/data) and home fixture
# (tests/fixtures/homes). chezmoi from KIT_CHEZMOI, else the PATH. On Windows the profile script is left out
# (`--exclude scripts`): it edits the real profile there, so it is proved by hand (docs/install.md "Proved").
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
    $script:data = Join-Path $PSScriptRoot 'fixtures/data'
    $script:homes = Join-Path $PSScriptRoot 'fixtures/homes'
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "apply-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null
    Import-Module (Join-Path $script:root 'tools/kitx/Block.psm1') -Force
    $script:blocks = (Get-Content -Raw (Join-Path $script:root 'home/.chezmoidata/blocks.json') | ConvertFrom-Json).kit_blocks
    $script:linux = $IsLinux

    function script:NewHome([string]$Fixture = 'empty') {
        $h = Join-Path $script:tmp ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory $h | Out-Null
        Copy-Item -Recurse -Force (Join-Path $script:homes "$Fixture/*") $h
        Get-ChildItem -Force (Join-Path $script:homes $Fixture) -Filter '.*' | Copy-Item -Recurse -Force -Destination $h
        Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $h '.keep')
        $h
    }
    function script:Config([string]$Fixture, [string[]]$Drop = @(), [string[]]$Add = @()) {
        # A data fixture, optionally with lines dropped (by key) or added under [data.kit].
        $lines = Get-Content (Join-Path $script:data "$Fixture.toml")
        $lines = $lines | Where-Object { $l = $_; -not ($Drop | Where-Object { $l -match "^\s*$_\s*=" }) }
        $out = foreach ($l in $lines) { $l; if ($l -eq '[data.kit]') { $Add } }
        $f = Join-Path $script:tmp "$([guid]::NewGuid()).toml"
        Set-Content -LiteralPath $f -Value $out
        $f
    }
    function script:Cz([string]$Home_, [string]$Cfg, [string[]]$A, [string]$Xdg = (Join-Path $Home_ '.config')) {
        # chezmoi on a throwaway home; HOME too, so pwsh's profile (Linux) is the home's.
        $saved = @{ HOME = $env:HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME }
        try {
            $env:HOME = $Home_; $env:XDG_CONFIG_HOME = $Xdg
            $all = @('--source', $script:root, '--destination', $Home_, '--config', $Cfg,
                '--persistent-state', "$Home_.state", '--cache', "$Home_.cache", '--no-tty') + $A
            if ($IsWindows -and $A[0] -in 'apply', 'status') { $all += @('--exclude', 'scripts') }
            $out = & $script:cz @all 2>&1
            [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
        } finally { $env:HOME = $saved.HOME; $env:XDG_CONFIG_HOME = $saved.XDG_CONFIG_HOME }
    }
    function script:Hash([string]$Path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash }
    function script:InitTemplate([string]$Cfg, [string[]]$A) {
        $t = Join-Path $script:root 'home/.chezmoi.toml.tmpl'
        $out = '' | & $script:cz --source $script:root --config $Cfg execute-template --init --no-tty @A --file $t 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'chezmoi apply, twice' {
    It '<_>: the second apply leaves nothing for chezmoi status' -ForEach @('default', 'homelab', 'work', 'own-name', 'headless-site') {
        $h = NewHome 'empty'; $c = Config $_
        (Cz $h $c 'apply').Code | Should -Be 0
        (Cz $h $c 'apply').Code | Should -Be 0
        $s = Cz $h $c 'status'
        $s.Code | Should -Be 0
        $s.Out | Should -BeNullOrEmpty
    }
    It 'keeps the foreign blocks byte for byte' {
        $h = NewHome 'foreign-blocks'; $c = Config 'homelab'
        $bashrc = [IO.File]::ReadAllText((Join-Path $h '.bashrc'))
        $ssh = [IO.File]::ReadAllText((Join-Path $h '.ssh/config'))
        (Cz $h $c 'apply').Code | Should -Be 0
        if ($script:linux) { [IO.File]::ReadAllText((Join-Path $h '.bashrc')).StartsWith($bashrc) | Should -BeTrue }
        [IO.File]::ReadAllText((Join-Path $h '.ssh/config')).EndsWith($ssh) | Should -BeTrue
        (Cz $h $c 'apply').Code | Should -Be 0
        (Cz $h $c 'status').Out | Should -BeNullOrEmpty
    }
    It 'stops on damaged marks and leaves the file alone' -Skip:(-not $IsLinux) {
        $h = NewHome 'damaged-marks'; $c = Config 'homelab'
        $before = Hash (Join-Path $h '.bashrc')
        $r = Cz $h $c 'apply'
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match '\.bashrc'
        $r.Out | Should -Match 'the marks are damaged \(BEGIN without END\)'
        Hash (Join-Path $h '.bashrc') | Should -Be $before
    }
    It 'headless-site writes no ssh config, no git config, nothing of a terminal or editor' {
        $h = NewHome 'empty'; $c = Config 'headless-site'
        (Cz $h $c 'apply').Code | Should -Be 0
        Test-Path (Join-Path $h '.ssh') | Should -BeFalse
        Test-Path (Join-Path $h '.config/git') | Should -BeFalse
        $managed = (Cz $h $c 'managed').Out -split "`n"
        $managed | Where-Object { $_ -match '^(\.ssh|\.config[/\\](git|wezterm|Code)|AppData)' } | Should -BeNullOrEmpty
    }
    It 'refuses <Name>' -ForEach @(
        @{ Name = 'an unknown value'; Add = @('    color = "x"'); Fixture = 'homelab'; Drop = @(); Want = 'color is no key of the kit' }
        @{ Name = 'a value not in the list'; Add = @(); Fixture = 'homelab'; Drop = @('atuin'); Extra = '    atuin = "maybe"'; Want = "atuin can't be 'maybe'" }
        @{ Name = 'a value the profile fixes otherwise'; Add = @('    atuin = "init"'); Fixture = 'work'; Drop = @(); Want = "atuin can't be 'init' with profile 'work'" }
        @{ Name = 'a skip item not in the list'; Add = @('    skip = ["vim"]'); Fixture = 'homelab'; Drop = @('skip'); Want = "skip can't be 'vim'" }
        @{ Name = 'a bool given as text'; Add = @(); Fixture = 'homelab'; Drop = @('desktop'); Extra = '    desktop = "yes"'; Want = "desktop can't be 'yes'" }
    ) {
        $add = $Add; if ($_.ContainsKey('Extra')) { $add = @($_.Extra) }
        $h = NewHome 'empty'; $c = Config $Fixture -Drop $Drop -Add $add
        $r = Cz $h $c 'apply'
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match ([regex]::Escape($Want))
        @(Get-ChildItem -Force $h).Count | Should -Be 0
    }
    It 'applies a profile of its own as given' {
        $h = NewHome 'empty'; $c = Config 'own-name'
        (Cz $h $c 'apply').Code | Should -Be 0
        Get-Content (Join-Path $h '.config/git/config') -Raw | Should -Match 'name = "Kit Tester"'
    }
    It 'refuses a profile of its own with a key missing' {
        $h = NewHome 'empty'; $c = Config 'own-name' -Drop @('secrets')
        $r = Cz $h $c 'apply'
        $r.Code | Should -Not -Be 0
        $r.Out | Should -Match "secrets is not set and profile 'lab-b' fixes nothing"
    }
    It 'a profile folder that moved gets the block at the next apply' -Skip:(-not $IsLinux) {
        # pwsh's profile follows XDG_CONFIG_HOME on Linux as it follows Documents on Windows
        $h = NewHome 'empty'; $c = Config 'homelab'
        (Cz $h $c 'apply').Code | Should -Be 0
        $moved = Join-Path $h 'moved'
        (Cz $h $c 'status' -Xdg $moved).Out | Should -Match 'R \.chezmoiscripts/profile\.ps1'
        (Cz $h $c 'apply' -Xdg $moved).Code | Should -Be 0
        Get-KitBlock (Join-Path $moved 'powershell/profile.ps1') | Should -Be ([string[]]$script:blocks.pwsh)
        (Cz $h $c 'status' -Xdg $moved).Out | Should -BeNullOrEmpty
    }
    It 'the default profile writes no [user] in git config' {
        $h = NewHome 'empty'; $c = Config 'default'
        (Cz $h $c 'apply').Code | Should -Be 0
        Get-Content (Join-Path $h '.config/git/config') -Raw | Should -Not -Match '\[user\]'
    }
}

Describe 'the template and Set-KitBlock give the same bytes' {
    BeforeDiscovery {
        $script:texts = @(
            @{ Name = 'no file'; Bytes = $null }
            @{ Name = 'empty'; Bytes = [byte[]]@() }
            @{ Name = 'LF'; Bytes = [Text.Encoding]::UTF8.GetBytes("a`nb`n") }
            @{ Name = 'no last line end'; Bytes = [Text.Encoding]::UTF8.GetBytes("a`nb") }
            @{ Name = 'CRLF'; Bytes = [Text.Encoding]::UTF8.GetBytes("a`r`nb`r`n") }
            @{ Name = 'a UTF-8 mark'; Bytes = [byte[]](0xEF, 0xBB, 0xBF) + [Text.Encoding]::UTF8.GetBytes("é`n") }
            @{ Name = 'not UTF-8'; Bytes = [byte[]](0x23, 0x20, 0xE9, 0x0A) }
            @{ Name = 'empty marks in the middle'; Bytes = [Text.Encoding]::UTF8.GetBytes("a`n# BEGIN wiscokit`n# END wiscokit`nz`n") }
            @{ Name = 'an old block'; Bytes = [Text.Encoding]::UTF8.GetBytes("a`r`n# BEGIN wiscokit`r`nold`r`n# END wiscokit`r`nz") }
            @{ Name = 'foreign blocks'; Bytes = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'fixtures/homes/foreign-blocks/.bashrc')) }
        )
    }
    It '<Target>, <Name>' -ForEach ($script:texts | ForEach-Object { @(
                ($_ + @{ Target = '.ssh/config'; Lines = 'ssh'; Where = 'Top' }),
                ($_ + @{ Target = '.bashrc'; Lines = 'bash'; Where = 'End' })) }) {
        if ($Target -eq '.bashrc' -and -not $IsLinux) { Set-ItResult -Skipped -Because '.bashrc is not written on Windows'; return }
        $h = NewHome 'empty'; $c = Config 'homelab'
        $t = Join-Path $h $Target
        $ref = Join-Path $script:tmp "$([guid]::NewGuid()).ref"
        if ($null -ne $Bytes) {
            New-Item -ItemType Directory -Force (Split-Path $t) | Out-Null
            [IO.File]::WriteAllBytes($t, $Bytes); [IO.File]::WriteAllBytes($ref, $Bytes)
        }
        $got = Join-Path $script:tmp "$([guid]::NewGuid()).got"
        (Cz $h $c 'cat', '--output', $got, $t).Code | Should -Be 0
        Set-KitBlock -Path $ref -Lines ([string[]]$script:blocks.($Lines)) -Where $Where | Out-Null
        [Convert]::ToHexString([IO.File]::ReadAllBytes($got)) | Should -Be ([Convert]::ToHexString([IO.File]::ReadAllBytes($ref)))
    }
}

Describe 'chezmoi init asks only what the profile leaves open' {
    BeforeAll {
        $script:empty = Join-Path $script:tmp 'empty.toml'; Set-Content $script:empty ''
        $script:P = 'profile (default, work, homelab, or own: a name of your own)'
        $script:D = 'desktop (false on a headless host: no terminal, editor or fonts)'
    }
    It 'default: only desktop (not even that on Windows)' {
        $a = @('--promptChoice', "$script:P=default")
        if (-not $IsWindows) { $a += @('--promptBool', "$script:D=false") }
        $r = InitTemplate $script:empty $a
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'atuin = "off"'
        $r.Out | Should -Match 'command = "pwsh"'
        # the clone is remembered wherever it is (.chezmoiroot points chezmoi into home/)
        # (chezmoi writes it with / on Windows too, which it reads back the same)
        $line = $r.Out -split "`n" | Where-Object { $_ -like 'sourceDir = *' }
        $dir = ($line -replace '^sourceDir = ', '') | ConvertFrom-Json
        [IO.Path]::GetFullPath($dir).TrimEnd('\', '/') | Should -Be ([IO.Path]::GetFullPath($script:root).TrimEnd('\', '/'))
    }
    It 'work: atuin is fixed, secrets asked with a warning line' {
        $a = @('--promptChoice', "$script:P=work", '--promptString', "git name (your commits' author name)=T",
            '--promptString', "git email (your commits' author address)=t@example.com",
            '--promptChoice', 'secrets (off, bitwarden: templates may call the bw CLI)=off')
        if (-not $IsWindows) { $a += @('--promptBool', "$script:D=true") }
        $r = InitTemplate $script:empty $a
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'atuin = "off"'
        $r.Out | Should -Match 'a password manager'
    }
    It 'a name of one''s own is asked for after "own"' {
        $a = @('--promptChoice', "$script:P=own", '--promptString', 'own profile name (lowercase letters, digits, - or _)=lab-b',
            '--promptString', "git name (your commits' author name)=T", '--promptString', "git email (your commits' author address)=",
            '--promptChoice', 'atuin (off, init: the kit starts it, site: a site''s own block does)=site',
            '--promptChoice', 'secrets (off, bitwarden: templates may call the bw CLI)=off')
        if (-not $IsWindows) { $a += @('--promptBool', "$script:D=false") }
        $r = InitTemplate $script:empty $a
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'profile = "lab-b"'
    }
    It 'an existing config: nothing is asked, every value kept' {
        $r = InitTemplate (Join-Path $script:data 'own-name.toml') @()
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'profile = "lab-b"'
        $r.Out | Should -Match 'terminal_font = "Cascadia Mono"'
    }
    It 'an unanswered prompt shows (execute-template gives back its text): <_>' -ForEach @('default', 'existing') {
        # With no answer, execute-template --init returns a prompt's own text as the value: so a value holding a
        # prompt's words is a question that was asked, and none must be in these two.
        $r = if ($_ -eq 'default') { InitTemplate $script:empty @('--promptChoice', "$script:P=default") }
             else { InitTemplate (Join-Path $script:data 'own-name.toml') @() }
        $r.Code | Should -Be 0
        $r.Out | Should -Not -Match 'your commits|templates may call|the kit starts it'
        if ($IsWindows -or $_ -eq 'existing') { $r.Out | Should -Not -Match 'headless host' }
    }
}

Describe 'non-interactive shells are untouched' -Skip:(-not $IsLinux) {
    BeforeAll {
        function script:Shell([string]$H, [string[]]$A, [string[]]$Env = @()) {
            # stdout, then stderr: one stream of both would interleave by timing, and the two runs must compare
            $e = Join-Path $script:tmp "stderr-$([guid]::NewGuid())"
            $out = @(& env -i "HOME=$H" 'PATH=/usr/bin:/bin' 'TERM=dumb' @Env bash @A 2>$e) + @(Get-Content -LiteralPath $e)
            (($out | Where-Object { $_ -notmatch 'terminal process group|no job control' }) -join "`n").Replace($H, '~')
        }
        $script:with = NewHome 'foreign-blocks'; $script:without = NewHome 'foreign-blocks'
        (Cz $script:with (Config 'homelab') 'apply').Code | Should -Be 0
    }
    It 'bash -c: env, aliases and bindings are the same with and without the kit' {
        $cmd = @('-c', 'env | sort; alias; bind -p')
        Shell $script:with $cmd | Should -BeExactly (Shell $script:without $cmd)
    }
    It 'bash -ic with CLAUDECODE=1: the same' {
        $cmd = @('-ic', 'env | sort; alias')
        Shell $script:with $cmd @('CLAUDECODE=1') | Should -BeExactly (Shell $script:without $cmd @('CLAUDECODE=1'))
    }
}

Describe 'the commit hook of the kit''s clone' -Skip:(-not (Get-Command git -ErrorAction SilentlyContinue)) {
    BeforeAll {
        # A clone of this checkout as chezmoi's source, so the script's working tree is a throwaway one.
        $script:clone = Join-Path $script:tmp 'clone'
        & git clone --quiet --no-hardlinks $script:root $script:clone 2>&1 | Out-Null
        & git -C $script:clone config --unset core.hooksPath 2>$null
        $t = Join-Path $script:root 'home/.chezmoiscripts/run_onchange_after_repo-hooks.ps1.tmpl'
        $script:hookScript = Join-Path $script:tmp 'repo-hooks.ps1'
        $c = Config 'default'
        $out = & $script:cz --source $script:clone --config $c execute-template --no-tty --file $t 2>&1
        Set-Content -LiteralPath $script:hookScript -Value $out
    }
    It 'the first run turns it on and says so, the second says nothing' {
        (& pwsh -NoLogo -NoProfile -File $script:hookScript) | Should -Match 'the commit hook is on'
        & git -C $script:clone config --get core.hooksPath | Should -Be '.githooks'
        (& pwsh -NoLogo -NoProfile -File $script:hookScript) | Should -BeNullOrEmpty
    }
}
