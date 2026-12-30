# kitx doctor and kitx status on a throwaway home set up as a machine would be (chezmoi's config in it).
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:kitx = Join-Path $script:root 'tools/kitx.ps1'
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
    $script:h = Join-Path ([IO.Path]::GetTempPath()) "doctor-$([guid]::NewGuid())"
    New-Item -ItemType Directory (Join-Path $script:h '.config/chezmoi') -Force | Out-Null
    $cfg = Get-Content (Join-Path $PSScriptRoot 'fixtures/data/homelab.toml')
    $src = $script:root.Replace('\', '/')
    Set-Content (Join-Path $script:h '.config/chezmoi/chezmoi.toml') (@("sourceDir = `"$src`"") + $cfg)
    $script:saved = @{ HOME = $env:HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME; USERPROFILE = $env:USERPROFILE; KIT_CHEZMOI = $env:KIT_CHEZMOI }
    $env:HOME = $script:h; $env:XDG_CONFIG_HOME = Join-Path $script:h '.config'; $env:KIT_CHEZMOI = $script:cz
    if ($IsWindows) { $env:USERPROFILE = $script:h }
    $a = @('apply', '--no-tty'); if ($IsWindows) { $a += @('--exclude', 'scripts') }
    & $script:cz @a 2>&1 | Out-Null
    function script:Kitx([string[]]$A) {
        $out = & pwsh -NoProfile -File $script:kitx @A 2>&1
        [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($out -join "`n") }
    }
    function script:Rows { (Kitx 'doctor', '--json').Out | ConvertFrom-Json }
}
AfterAll {
    foreach ($k in $script:saved.Keys) { [Environment]::SetEnvironmentVariable($k, $script:saved[$k]) }
    Remove-Item -Recurse -Force $script:h -ErrorAction SilentlyContinue
}

Describe 'kitx doctor' {
    It 'has a row for chezmoi, the data, the blocks, the hook, the patterns' {
        $names = (Rows).Name
        foreach ($n in 'chezmoi', 'data', 'block ~/.ssh/config', 'hook', 'patterns') { $names | Should -Contain $n }
        if (-not $IsWindows) { $names | Should -Contain 'block ~/.bashrc'; $names | Should -Contain 'start bash' }
    }
    It 'says ok for the data and the blocks after an apply' {
        $r = Rows
        ($r | Where-Object Name -EQ 'data').State | Should -Be 'ok'
        ($r | Where-Object Name -EQ 'block ~/.ssh/config').State | Should -Be 'ok'
        if (-not $IsWindows) { ($r | Where-Object Name -EQ 'block pwsh profile').State | Should -Be 'ok' }
    }
    It 'says stale, and exits 1, for damaged marks' {
        $f = Join-Path $script:h '.ssh/config'
        $keep = [IO.File]::ReadAllBytes($f)
        try {
            Add-Content $f '# BEGIN wiscokit'
            $r = Kitx 'doctor', '--json'
            $r.Code | Should -Be 1
            $row = ($r.Out | ConvertFrom-Json) | Where-Object Name -EQ 'block ~/.ssh/config'
            $row.State | Should -Be 'stale'
            $row.Detail | Should -Match 'the marks are damaged'
        } finally { [IO.File]::WriteAllBytes($f, $keep) }
    }
    It 'says off for a part in skip' {
        $c = Join-Path $script:h '.config/chezmoi/chezmoi.toml'
        $keep = Get-Content $c
        try {
            Set-Content $c ($keep -replace '^(\s*)skip = \["packages"\]', '$1skip = ["ssh", "packages"]')
            ((Rows) | Where-Object Name -EQ 'block ~/.ssh/config').State | Should -Be 'off'
        } finally { Set-Content $c $keep }
    }
    It 'names a wrong value in the data row' {
        $c = Join-Path $script:h '.config/chezmoi/chezmoi.toml'
        $keep = Get-Content $c
        try {
            Set-Content $c ($keep -replace 'atuin = "init"', 'atuin = "maybe"')
            $row = (Rows) | Where-Object Name -EQ 'data'
            $row.State | Should -Be 'stale'
            $row.Detail | Should -Match "atuin can't be 'maybe'"
        } finally { Set-Content $c $keep }
    }
}

Describe 'the start budget' {
    It 'is 300 ms, and 800 ms on Windows' {
        Import-Module (Join-Path $script:root 'tools/kitx/Doctor.psm1') -Force
        Get-KitStartBudget -Windows $false | Should -Be 300
        Get-KitStartBudget -Windows $true | Should -Be 800
    }
}

Describe 'kitx status' {
    It 'says nothing is to do after an apply' {
        $r = Kitx 'status'
        $r.Code | Should -Be 0
        if ($IsWindows) {
            # the apply above left out the scripts (the profile script edits the real profile on Windows): only the
            # profile, VS Code, commit-hook, releases and LeopardWM scripts, and the profiles the first writes, are to do
            $r.Out -split "`n" | Where-Object {
                $_ -notmatch '^\.chezmoiscripts/(profile|vscode|repo-hooks|releases|leopardwm|kitx-path|wt-profiles|console)\.ps1: the next apply runs this script$' -and
                $_ -notmatch 'chezmoi apply puts it back' } | Should -BeNullOrEmpty
        } else { $r.Out | Should -Match 'nothing to do' }
    }
    It 'names a file changed here and what the next apply does' {
        $f = Join-Path $script:h '.config/git/config'
        $keep = [IO.File]::ReadAllBytes($f)
        try {
            Add-Content $f '# a line of the person'
            (Kitx 'status').Out | Should -Match '\.config/git/config: changed here since the kit last wrote it; the next apply changes it'
        } finally { [IO.File]::WriteAllBytes($f, $keep) }
    }
    It 'puts a status line in words: <Line>' -ForEach @(
        @{ Line = ' A .config/x'; Want = '.config/x: the next apply adds it' }
        @{ Line = ' R .chezmoiscripts/p.ps1'; Want = '.chezmoiscripts/p.ps1: the next apply runs this script' }
        @{ Line = 'D  .bashrc'; Want = '.bashrc: deleted here since the kit last wrote it' }
    ) {
        Import-Module (Join-Path $script:root 'tools/kitx/Status.psm1') -Force
        ConvertTo-KitStatusWord $Line | Should -BeExactly $Want
    }
}
