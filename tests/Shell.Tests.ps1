# The shell's part: kit.ps1 and kit.bash applied to throwaway homes, run with stub tools on a PATH of their own
# (each stub prints what the real tool's init would, in short). Linux only: on Windows the profile is the user's
# own, so pwsh's side is proved at the screen (docs/shell.md "What was seen").
BeforeDiscovery { $script:linux = $IsLinux }
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "shell-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null

    $script:stubs = @{
        starship = @{
            'init bash --print-full-init'       = "PS1='stub$ '; __kit_stub_starship=1"
            'init powershell --print-full-init' = "function global:prompt { 'stub> ' }; `$global:KitStubStarship = 1"
        }
        zoxide   = @{
            'init bash'       = 'z() { :; }; zi() { :; }'
            'init powershell' = 'function global:z {}; function global:zi {}'
        }
        fzf      = @{
            '--bash' = @(
                'if [[ ${FZF_CTRL_R_COMMAND-x} != "" ]]; then bind -m emacs-standard -x ''"\C-r": __fzf_history__''; fi'
                'bind -m emacs-standard -x ''"\C-t": fzf-file-widget'''
            ) -join "`n"
        }
        eza      = @{}
        atuin    = @{
            'init bash --disable-up-arrow'       = 'bind -m emacs-standard -x ''"\C-r": __atuin_history'''
            'init powershell --disable-up-arrow' = "Set-PSReadLineKeyHandler -Chord Ctrl+r -BriefDescription 'Runs Atuin search' -ScriptBlock {}"
        }
    }
    function script:NewBin([string[]]$Without = @(), [hashtable]$Override = @{}) {
        # A PATH of its own: the stubs (less $Without), and links to the few real programs the shells need.
        $bin = Join-Path $script:tmp "bin-$([guid]::NewGuid())"
        New-Item -ItemType Directory $bin | Out-Null
        foreach ($name in $script:stubs.Keys) {
            if ($Without -contains $name) { continue }
            $cases = if ($Override.ContainsKey($name)) { $Override[$name] } else { $script:stubs[$name] }
            $text = @('#!/bin/sh', 'case "$*" in', "'--version') echo '$name 1.0.0' ;;")
            foreach ($k in $cases.Keys) { $text += @("'$k') cat <<'KITSTUB'", $cases[$k], 'KITSTUB', ';;') }
            $text += 'esac'
            $f = Join-Path $bin $name
            Set-Content -LiteralPath $f -Value $text
            & chmod +x $f
        }
        foreach ($real in 'pwsh', 'bash', 'sh', 'cat', 'env', 'git') {
            $src = (Get-Command $real -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
            New-Item -ItemType SymbolicLink -Path (Join-Path $bin $real) -Target $src | Out-Null
        }
        $bin
    }
    function script:NewHome([string]$Atuin = 'off', [string[]]$Skip = @('packages')) {
        $h = Join-Path $script:tmp ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory $h | Out-Null
        $cfg = (Get-Content (Join-Path $PSScriptRoot 'fixtures/data/homelab.toml')) | ForEach-Object {
            if ($_ -match '^\s*atuin\s*=') { "    atuin = `"$Atuin`"" }
            elseif ($_ -match '^\s*skip\s*=') { '    skip = [' + (($Skip | ForEach-Object { "`"$_`"" }) -join ', ') + ']' }
            else { $_ }
        }
        $c = "$h.toml"; Set-Content -LiteralPath $c -Value $cfg
        $saved = @{ HOME = $env:HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME }
        try {
            $env:HOME = $h; $env:XDG_CONFIG_HOME = Join-Path $h '.config'
            $out = & $script:cz --source $script:root --destination $h --config $c --persistent-state "$h.state" --cache "$h.cache" --no-tty apply 2>&1
            if ($LASTEXITCODE -ne 0) { throw "chezmoi apply: $out" }
        } finally { $env:HOME = $saved.HOME; $env:XDG_CONFIG_HOME = $saved.XDG_CONFIG_HOME }
        $h
    }
    function script:Pwsh([string]$H, [string]$Bin, [string]$Command, [string[]]$Env = @()) {
        # An interactive pwsh (-NoExit) with the home's profile; what it printed, the noise of a missing tty left out.
        $out = & env -i "HOME=$H" "XDG_CONFIG_HOME=$H/.config" "PATH=$Bin" 'TERM=xterm-256color' @Env pwsh -NoLogo -NoExit -Command "$Command; exit" 2>&1
        (@($out) -join "`n").Trim()
    }
    function script:Bash([string]$H, [string]$Bin, [string]$Command, [string[]]$Env = @()) {
        $out = & env -i "HOME=$H" "PATH=$Bin" 'TERM=xterm-256color' @Env bash -i -c $Command 2>&1
        ((@($out) | Where-Object { "$_" -notmatch 'terminal process group|no job control|line editing not enabled' }) -join "`n").Trim()
    }
    $script:handler = '(Get-PSReadLineKeyHandler -Chord {0}).Function'
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'the shell, every tool there' -Skip:(-not $script:linux) {
    BeforeAll { $script:h = NewHome 'off'; $script:bin = NewBin }
    It 'pwsh: the block prints nothing' { Pwsh $script:h $script:bin '$null' | Should -BeNullOrEmpty }
    It 'bash: the block prints nothing' { Bash $script:h $script:bin 'true' | Should -BeNullOrEmpty }
    It 'pwsh: z, zi, ll, la, lt and kitx are there, Starship''s prompt too' {
        Pwsh $script:h $script:bin '(Get-Command z, zi, ll, la, lt, kitx).Name -join ","; $global:KitStubStarship' | Should -Be "z,zi,ll,la,lt,kitx`n1"
    }
    It 'bash: z, zi and the aliases are there, Starship''s prompt too' {
        Bash $script:h $script:bin 'echo "$(type -t z),$(type -t zi),"; alias ll la lt; echo $__kit_stub_starship' |
            Should -Be "function,function,`nalias ll='eza -l'`nalias la='eza -la'`nalias lt='eza --tree'`n1"
    }
    It 'cat and ls are not aliased' {
        Pwsh $script:h $script:bin '[bool](Get-Alias cat, ls -ErrorAction Ignore)' | Should -Be 'False'
        Bash $script:h $script:bin 'alias cat ls 2>/dev/null; echo $?' | Should -Be '1'
    }
    It 'pwsh: ListView, HistoryAndPlugin, Windows mode, no duplicates' {
        $o = Pwsh $script:h $script:bin '$o = Get-PSReadLineOption; "$($o.PredictionViewStyle) $($o.PredictionSource) $($o.EditMode) $($o.HistoryNoDuplicates)"'
        $o | Should -Be 'ListView HistoryAndPlugin Windows True'
    }
    It 'pwsh: a terminal under 50 columns starts inline, a wide one with the list (the console''s own size)' {
        $views = foreach ($cols in 40, 120) {
            $cmd = '"VIEW=" + (Get-PSReadLineOption).PredictionViewStyle; exit'
            $inner = "stty cols $cols rows 30; env -i HOME=$script:h XDG_CONFIG_HOME=$script:h/.config PATH=$script:bin " +
                "TERM=xterm-256color pwsh -NoLogo -NoExit -Command '" + $cmd + "'"
            $out = & script -qec $inner /dev/null 2>&1
            ((@($out) -join "`n") -replace "`e\[[0-9;?]*[A-Za-z]", '' | Select-String -Pattern 'VIEW=(\w+)' -AllMatches).Matches[-1].Groups[1].Value
        }
        $views | Should -Be @('InlineView', 'ListView')
    }
    It 'pwsh: the view follows the window''s size at each prompt, F2''s choice kept until the size crosses 50 by 5' {
        $o = Pwsh $script:h $script:bin ('[bool](Get-Command Invoke-Starship-PreCommand -ErrorAction Ignore); ' +
            '__kitViewFollow 40 30; (Get-PSReadLineOption).PredictionViewStyle; ' +
            '__kitViewFollow 120 30; (Get-PSReadLineOption).PredictionViewStyle; ' +
            'Set-PSReadLineOption -PredictionViewStyle InlineView; __kitViewFollow 130 40; (Get-PSReadLineOption).PredictionViewStyle; ' +
            '__kitViewFollow 60 4; __kitViewFollow 90 30; (Get-PSReadLineOption).PredictionViewStyle')
        ($o -split "`n") | Should -Be @('True', 'InlineView', 'ListView', 'InlineView', 'ListView')
    }
    It 'pwsh: Alt+Enter adds a line (Windows Terminal''s Shift+Enter of the kit)' {
        Pwsh $script:h $script:bin ($script:handler -f 'Alt+Enter') | Should -Be 'AddLine'
    }
    It 'pwsh: Ctrl+Space completes in a menu, F2 switches the view' {
        Pwsh $script:h $script:bin (($script:handler -f 'Ctrl+Spacebar') + '; ' + ($script:handler -f 'F2')) | Should -Be "MenuComplete`nSwitchPredictionView"
    }
    It 'pwsh: fzf''s pickers on Ctrl+T, Alt+C and, with atuin off, Alt+R' {
        $o = Pwsh $script:h $script:bin ((('Ctrl+t', 'Alt+c', 'Alt+r') | ForEach-Object { $script:handler -f $_ }) -join '; ')
        ($o -split "`n") | Should -Be @('fzf: a file', 'fzf: a folder', 'fzf: the history')
    }
    It 'pwsh: the kit leaves no variable of its own behind' {
        Pwsh $script:h $script:bin '(Get-Variable kit* -ErrorAction Ignore | Where-Object Name -NE KitStubStarship).Name -join ","' | Should -BeNullOrEmpty
    }
    It 'a non-interactive pwsh -c loads nothing of the kit' {
        $o = & env -i "HOME=$script:h" "XDG_CONFIG_HOME=$script:h/.config" "PATH=$script:bin" pwsh -NoLogo -c '[bool](Get-Command z, ll -ErrorAction Ignore); (Get-PSReadLineOption).PredictionViewStyle' 2>&1
        ($o -join ',') | Should -Not -Match 'True'
    }
}

Describe 'atuin by the flag' -Skip:(-not $script:linux) {
    BeforeAll { $script:bin = NewBin }
    It 'off: Ctrl+R is ReverseSearchHistory in pwsh and fzf''s in bash' {
        $h = NewHome 'off'
        Pwsh $h $script:bin ($script:handler -f 'Ctrl+r') | Should -Be 'ReverseSearchHistory'
        Bash $h $script:bin 'bind -X' | Should -Match '"\\C-r" "__fzf_history__"'
    }
    It 'site: neither shell binds Ctrl+R, the up arrow or fzf''s history key' {
        $h = NewHome 'site'
        Pwsh $h $script:bin ((('Ctrl+r', 'UpArrow', 'Alt+r') | ForEach-Object { $script:handler -f $_ }) -join '; ') |
            Should -Be "ReverseSearchHistory`nPreviousHistory"
        $b = Bash $h $script:bin 'bind -X; bind -q reverse-search-history; bind -q previous-history'
        $b | Should -Not -Match '__fzf_history__|__atuin'
        $b | Should -Match 'reverse-search-history can be invoked via "\\C-r"'
        $b | Should -Match 'previous-history can be invoked via .*"\\e\[A"'
    }
    It 'site, with an fzf older than FZF_CTRL_R_COMMAND: bash''s own Ctrl+R comes back' {
        $old = @{ '--bash' = 'bind -m emacs-standard -x ''"\C-r": __fzf_history__''' }
        $h = NewHome 'site'; $b2 = NewBin -Override @{ fzf = $old }
        Bash $h $b2 'bind -q reverse-search-history' | Should -Match 'reverse-search-history can be invoked via "\\C-r"'
    }
    It 'init: atuin holds Ctrl+R in both shells; the up arrow and the list stay' {
        $h = NewHome 'init'
        Pwsh $h $script:bin (($script:handler -f 'Ctrl+r') + '; ' + ($script:handler -f 'UpArrow') + '; (Get-PSReadLineOption).PredictionViewStyle') |
            Should -Be "Runs Atuin search`nPreviousHistory`nListView"
        $b = Bash $h $script:bin 'bind -X'
        $b | Should -Match '"\\C-r" "__atuin_history"'
        $b | Should -Not -Match '__fzf_history__'
    }
}

Describe 'a tool that is missing' -Skip:(-not $script:linux) {
    It 'Starship off the PATH: both shells start and print nothing, kitx doctor names it' {
        $h = NewHome 'off'; $bin = NewBin -Without 'starship'
        Pwsh $h $bin '$null' | Should -BeNullOrEmpty
        Bash $h $bin 'true' | Should -BeNullOrEmpty
        $cfgDir = Join-Path $h '.config/chezmoi'; New-Item -ItemType Directory $cfgDir -Force | Out-Null
        Set-Content (Join-Path $cfgDir 'chezmoi.toml') (@("sourceDir = `"$($script:root)`"") + (Get-Content "$h.toml"))
        $json = & env -i "HOME=$h" "XDG_CONFIG_HOME=$h/.config" "PATH=$bin" "KIT_CHEZMOI=$script:cz" pwsh -NoProfile -File (Join-Path $script:root 'tools/kitx.ps1') doctor --json 2>$null
        $row = ($json -join "`n" | ConvertFrom-Json) | Where-Object Name -EQ 'tool starship'
        $row.State | Should -Be 'missing'
    }
    It 'every tool off the PATH: the block prints nothing' {
        $h = NewHome 'init'; $bin = NewBin -Without 'starship', 'zoxide', 'fzf', 'eza', 'atuin'
        Pwsh $h $bin '$null' | Should -BeNullOrEmpty
        Bash $h $bin 'true' | Should -BeNullOrEmpty
    }
}

Describe 'an elevated shell on Windows, where winget''s links can''t be followed' -Skip:(-not $script:linux) {
    It 'passes over the linked tools in silence, keeps the others and the kept code' {
        # Windows refuses an elevated process a link a normal one made ("untrusted mount point"): ResolveLinkTarget
        # throws, the program doesn't start. Here the call in the applied kit.ps1 throws the same way.
        $h = NewHome 'off'; $bin = NewBin
        foreach ($n in 'zoxide', 'eza') {
            $real = Join-Path $bin "$n-real"; Move-Item (Join-Path $bin $n) $real
            New-Item -ItemType SymbolicLink -Path (Join-Path $bin $n) -Target $real | Out-Null
        }
        Pwsh $h $bin '[bool](Get-Command z -ErrorAction Ignore)' | Should -Be 'True'
        $kept = Join-Path $h '.cache/wiscokit/zoxide-init.ps1'; $was = (Get-FileHash $kept).Hash
        $kit = Join-Path $h '.local/share/wiscokit/ps/kit.ps1'
        $time = (Get-Item $kit).LastWriteTimeUtc
        $t = [IO.File]::ReadAllText($kit); $t | Should -Match 'ResolveLinkTarget\(\$true\)'
        [IO.File]::WriteAllText($kit, ($t -replace '\$\w+\.ResolveLinkTarget\(\$true\)', '[IO.File]::ReadAllText("/untrusted mount point")'))
        (Get-Item $kit).LastWriteTimeUtc = $time
        Pwsh $h $bin '[bool](Get-Command z, ll -ErrorAction Ignore), [bool]$global:KitStubStarship, [bool](Get-Command kitx)' | Should -Be "False`nTrue`nTrue"
        (Get-FileHash $kept).Hash | Should -Be $was
    }
}

Describe 'kitx outside the kit''s pwsh, on Windows' {
    BeforeAll {
        Import-Module (Join-Path $script:root 'tools/kitx/Common.psm1') -Force
        $script:shim = {
            $c = Join-Path $script:tmp 'shim.toml'; Copy-Item (Join-Path $PSScriptRoot 'fixtures/data/homelab.toml') $c -Force
            $out = & $script:cz --source $script:root --config $c --no-tty execute-template --file (Join-Path $script:root 'home/dot_local/bin/kitx.cmd.tmpl') 2>&1
            if ($LASTEXITCODE -ne 0) { throw "$out" }
            $out -join "`r`n"
        }
    }
    It 'kitx.cmd runs the clone''s kitx.ps1 in pwsh, its arguments and exit code passed on' {
        $t = & $script:shim
        $t | Should -Match '(?m)^@rem Generated by chezmoi'
        $t | Should -Match '(?m)^@pwsh -NoLogo -NoProfile -File ".*tools[/\\]kitx\.ps1" %\*\r?$'
    }
    It 'works in Windows PowerShell 5.1, as a program: no script policy of 5.1''s is asked' -Skip:(-not $IsWindows) {
        # Not started with -ExecutionPolicy: that is kept in the environment, and the pwsh behind kitx would take it over.
        $d = Join-Path $script:tmp 'shimbin'; $null = New-Item -ItemType Directory -Force $d
        [IO.File]::WriteAllText((Join-Path $d 'kitx.cmd'), (& $script:shim))
        $saved = $env:PATH
        try {
            $env:PATH = "$d;$saved"
            $out = powershell.exe -NoProfile -Command '(Get-Command kitx).CommandType.ToString(); kitx --help; $LASTEXITCODE; kitx wt-actions --nope; $LASTEXITCODE' 2>$null
        } finally { $env:PATH = $saved }
        $out[0] | Should -Be 'Application'
        $out[1] | Should -Match '^usage: kitx'
        $out | Should -Contain '0'
        $out[-1] | Should -Be '2'
    }
    It 'the PATH gets the folder once, what it has stays as written' {
        Get-KitPathWith -Path '%USERPROFILE%\a;C:\b;' -Dir 'C:\x\bin' | Should -Be '%USERPROFILE%\a;C:\b;C:\x\bin'
        Get-KitPathWith -Path '' -Dir 'C:\x\bin' | Should -Be 'C:\x\bin'
        Get-KitPathWith -Path 'C:\b;c:\X\bin\' -Dir 'C:\x\bin' | Should -BeNullOrEmpty
        $env:KIT_TEST_DIR = 'C:\x'
        try { Get-KitPathWith -Path '%KIT_TEST_DIR%\bin' -Dir 'C:\x\bin' | Should -BeNullOrEmpty } finally { $env:KIT_TEST_DIR = $null }
    }
    It 'is written to the registry with the value''s kind kept' -Skip:(-not $IsWindows) {
        $sub = "Software\wiscokit-test-$([guid]::NewGuid())"
        $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($sub)
        try {
            $k.SetValue('Path', '%USERPROFILE%\a', 'ExpandString')
            Add-KitUserPath -Dir 'C:\x\bin' -SubKey $sub | Should -Match "on the user's PATH"
            $k.GetValue('Path', '', 'DoNotExpandEnvironmentNames') | Should -Be '%USERPROFILE%\a;C:\x\bin'
            $k.GetValueKind('Path') | Should -Be 'ExpandString'
            Add-KitUserPath -Dir 'C:\x\bin' -SubKey $sub | Should -BeNullOrEmpty
        } finally { $k.Dispose(); [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($sub) }
    }
}

Describe 'site.d and skip' -Skip:(-not $script:linux) {
    It 'site.d/10-a and 20-b load in that order, after everything else' {
        $h = NewHome 'init'; $bin = NewBin
        $d = Join-Path $h '.config/wiscokit/site.d'; New-Item -ItemType Directory $d | Out-Null
        Set-Content (Join-Path $d '20-b.ps1') '$global:KitOrder += ",b"'
        Set-Content (Join-Path $d '10-a.ps1') '$global:KitOrder = "a:" + (Get-PSReadLineKeyHandler -Chord Ctrl+r).Function + ":" + [bool](Get-Command z, ll -ErrorAction Ignore)'
        Set-Content (Join-Path $d '20-b.sh') 'KIT_ORDER="$KIT_ORDER,b"'
        Set-Content (Join-Path $d '10-a.sh') 'case "$(bind -X)" in *__atuin_history*) a=1 ;; *) a=0 ;; esac; KIT_ORDER="a:$(type -t z):$a"'
        Pwsh $h $bin '$global:KitOrder' | Should -Be 'a:Runs Atuin search:True,b'
        Bash $h $bin 'echo $KIT_ORDER' | Should -Be 'a:function:1,b'
    }
    It 'skip starship: no starship.toml and no Starship in either shell' {
        $h = NewHome 'off' @('packages', 'starship'); $bin = NewBin
        Test-Path (Join-Path $h '.config/starship.toml') | Should -BeFalse
        Pwsh $h $bin '[bool]$global:KitStubStarship' | Should -Be 'False'
        Bash $h $bin 'echo "[${__kit_stub_starship-}]"' | Should -Be '[]'
    }
    It 'kitx on the PATH runs kitx.ps1 of the clone' {
        $h = NewHome 'off'
        & (Join-Path $h '.local/bin/kitx') --help | Select-Object -First 1 | Should -Match '^usage: kitx'
    }
}

Describe 'the init code kept in ~/.cache/wiscokit' -Skip:(-not $script:linux) {
    It 'is made once, used while the tool is the same, made again when the tool changes' {
        $h = NewHome 'off'; $bin = NewBin
        $f = Join-Path $h '.cache/wiscokit/zoxide-init.ps1'
        Pwsh $h $bin '$null' | Should -BeNullOrEmpty
        Get-Content $f -TotalCount 1 | Should -Match '^# key: .*zoxide\|'
        $t = (Get-Item $f).LastWriteTimeUtc
        Pwsh $h $bin '$null' | Should -BeNullOrEmpty
        (Get-Item $f).LastWriteTimeUtc | Should -Be $t
        # a new version: another file of another size
        $new = @{ 'init powershell' = 'function global:z { "new" }; function global:zi {}' }
        $bin2 = NewBin -Override @{ zoxide = $new }
        Pwsh $h $bin2 'z' | Should -Be 'new'
        Get-Content -Raw $f | Should -Match '"new"'
    }
    It 'is made again when kit.ps1 changes (another way of making it)' {
        $h = NewHome 'off'; $bin = NewBin
        $f = Join-Path $h '.cache/wiscokit/zoxide-init.ps1'
        Pwsh $h $bin '$null' | Should -BeNullOrEmpty
        $key = Get-Content $f -TotalCount 1
        $kit = Join-Path $h '.local/share/wiscokit/ps/kit.ps1'
        (Get-Item $kit).LastWriteTimeUtc = (Get-Item $kit).LastWriteTimeUtc.AddMinutes(1)
        Pwsh $h $bin '$null' | Should -BeNullOrEmpty
        Get-Content $f -TotalCount 1 | Should -Not -Be $key
    }
    It 'a cache folder that can''t be written: the shell starts all the same' {
        $h = NewHome 'off'; $bin = NewBin
        New-Item -ItemType File (Join-Path $h '.cache/wiscokit') -Force | Out-Null
        Pwsh $h $bin '(Get-Command z).Name' | Should -Be 'z'
    }
}
