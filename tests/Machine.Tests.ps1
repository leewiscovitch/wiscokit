# The kit's machine-scope Windows releases (LeopardWM; docs/leopardwm.md), with Defender faked: the exclusion before
# the unpack and read back, a policy that ignores local exclusions, a refused or dropped exclusion, a bad zip, a bad
# pinned file (in the zip, and in place), the undo of each, the removal, doctor's rows, the apply's line (no
# elevation, a key off), the command's refusals, and the pins (LeopardWM's in windows.json).
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $script:root 'tools/kitx/Machine.psm1') -Force
    Import-Module (Join-Path $script:root 'tools/kitx/WezTerm.psm1') -Force
    $script:kitx = Join-Path $script:root 'tools/kitx.ps1'
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "machine-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null

    function script:NewDir { $d = Join-Path $script:tmp ([guid]::NewGuid().ToString()); New-Item -ItemType Directory $d | Out-Null; $d }
    function script:Sha([string]$Path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant() }
    function script:NewTool([string]$Daemon = 'a daemon', [string]$PinDaemon) {
        # a zip with one folder holding tiler.exe and tilerctl.exe (text standing in), and its tool entry
        $s = NewDir; $top = 'Tiler-1.0-x86_64-windows'
        New-Item -ItemType Directory (Join-Path $s $top) | Out-Null
        Set-Content (Join-Path $s $top 'tiler.exe') $Daemon
        Set-Content (Join-Path $s $top 'tilerctl.exe') 'a cli'
        $z = Join-Path (NewDir) 'Tiler-1.0.zip'
        Compress-Archive -Path (Join-Path $s $top) -DestinationPath $z
        $pin = if ($PinDaemon) { $PinDaemon } else { Sha (Join-Path $s $top 'tiler.exe') }
        [pscustomobject]@{ name = 'tiler'; url = $z; version = '1.0'; sha256 = (Sha $z); dir = $top; into = 'Tiler'
            exe = 'tiler.exe'; link = ''; path = $false; replaces = $null; needs = @(); desktop = $true; scope = 'machine'
            files = [pscustomobject]@{ 'tiler.exe' = $pin; 'tilerctl.exe' = (Sha (Join-Path $s $top 'tilerctl.exe')) }
            exclude = @('tiler.exe'); key = 'tiler'; why = 'the tests' }
    }
    function script:NewMp([bool]$Running = $true, [bool]$Merge = $true, [bool]$Refuse = $false, [bool]$Drop = $false) {
        # Defender as a list in a hashtable; $Refuse throws on Add, $Drop accepts and forgets
        $st = @{ List = [Collections.Generic.List[string]]::new(); Calls = [Collections.Generic.List[string]]::new() }
        $st.Mp = @{
            Running = { $Running }.GetNewClosure()
            Merge = { $Merge }.GetNewClosure()
            Has = { param($p) $st.List.Contains($p) }.GetNewClosure()
            Add = { param($p) $st.Calls.Add("add $p"); if ($Refuse) { throw 'Operation failed with 0x800106ba' }; if (-not $Drop) { $st.List.Add($p) } }.GetNewClosure()
            Remove = { param($p) $st.Calls.Add("remove $p"); $null = $st.List.Remove($p) }.GetNewClosure()
        }
        $st
    }
    function script:Places { $p = NewDir; @{ ProgramFiles = (Join-Path $p 'Program Files'); State = (Join-Path $p 'pkg'); StartMenu = ''; NoMachinePath = $true } }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'a machine-scope release, installed' {
    It 'adds the exclusion first, installs, then is ok without adding it again' {
        $t = NewTool; $d = NewMp; $p = Places
        $out = @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)
        $want = Join-Path $p.ProgramFiles 'Tiler' 'tiler.exe'
        $out[0] | Should -Be "tiler: Defender exclusion $want added"
        $out[-1] | Should -BeLike 'tiler: installed 1.0 into *'
        $d.List | Should -Be @($want)
        Test-Path $want | Should -BeTrue
        @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)[-1] | Should -Be 'tiler: ok'
        @($d.Calls | Where-Object { $_ -like 'add *' }).Count | Should -Be 1
    }
    It 'puts a dropped exclusion back on the next run, and is ok' {
        $t = NewTool; $d = NewMp; $p = Places
        $null = Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p
        $d.List.Clear()
        $out = @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)
        $out[0] | Should -BeLike 'tiler: Defender exclusion * added'
        $out[-1] | Should -Be 'tiler: ok'
    }
    It 'refuses without elevation and touches nothing' {
        $t = NewTool; $d = NewMp; $p = Places
        @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $false @p)[-1] | Should -Match '^tiler: couldn''t: .*run in PowerShell as administrator$'
        $d.Calls.Count | Should -Be 0
        Test-Path $p.ProgramFiles | Should -BeFalse
    }
    It 'adds no exclusion where Defender isn''t the running antivirus, and says so' {
        $t = NewTool; $d = NewMp -Running $false; $p = Places
        $out = @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)
        $out[0] | Should -Be "tiler: Defender isn't the running antivirus: no exclusion"
        $out[-1] | Should -BeLike 'tiler: installed 1.0 *'
        $d.Calls.Count | Should -Be 0
    }
    It 'a dry run says what it would do and changes nothing' {
        $t = NewTool; $d = NewMp; $p = Places
        $out = @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $false -Dry @p)
        $out[0] | Should -BeLike 'tiler: would add the Defender exclusion *'
        $out[-1] | Should -BeLike 'tiler: would install 1.0 into *'
        $d.Calls.Count | Should -Be 0
        Test-Path $p.ProgramFiles | Should -BeFalse
    }
}

Describe 'a machine-scope release, refused' {
    It 'stops before anything when a policy ignores local exclusions' {
        $t = NewTool; $d = NewMp -Merge $false; $p = Places
        @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)[-1] | Should -Match 'DisableLocalAdminMerge.*nothing installed$'
        $d.Calls.Count | Should -Be 0
        Test-Path $p.ProgramFiles | Should -BeFalse
    }
    It 'stops when Defender refuses the exclusion' {
        $t = NewTool; $d = NewMp -Refuse $true; $p = Places
        @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)[-1] | Should -Match '^tiler: couldn''t: add the Defender exclusion .*0x800106ba$'
        Test-Path $p.ProgramFiles | Should -BeFalse
    }
    It 'stops when Defender doesn''t keep the exclusion' {
        $t = NewTool; $d = NewMp -Drop $true; $p = Places
        @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)[-1] | Should -Match "didn't keep the exclusion .*nothing installed$"
        Test-Path $p.ProgramFiles | Should -BeFalse
    }
    It 'unpacks nothing and takes its exclusion out when the zip''s sha256 isn''t the pin''s' {
        $t = NewTool; $t.sha256 = '0' * 64; $d = NewMp; $p = Places
        @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)[-1] | Should -Match '^tiler: couldn''t: the download''s sha256 is [0-9a-f]{64}, the pin says 0{64}$'
        $d.List.Count | Should -Be 0
        Test-Path $p.ProgramFiles | Should -BeFalse
    }
    It 'installs nothing when a pinned file in the zip differs, and takes its exclusion out' {
        $t = NewTool -PinDaemon ('1' * 64); $d = NewMp; $p = Places
        @(Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)[-1] | Should -Match '^tiler: couldn''t: in the zip, tiler\.exe''s sha256 is [0-9a-f]{64}, the pin says 1{64}$'
        $d.List.Count | Should -Be 0
        Test-Path (Join-Path $p.ProgramFiles 'Tiler') | Should -BeFalse
    }
    It 'keeps an exclusion that was there before a failed run' {
        $t = NewTool; $t.sha256 = '0' * 64; $d = NewMp; $p = Places
        $e = Join-Path $p.ProgramFiles 'Tiler' 'tiler.exe'; $d.List.Add($e)
        $null = Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p
        $d.List | Should -Be @($e)
    }
    It 'a moved pin installs again over the old folder' {
        $t = NewTool; $d = NewMp; $p = Places
        $null = Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p
        $t2 = NewTool -Daemon 'a newer daemon'
        @(Install-KitMachineRelease -Tool $t2 -Mp $d.Mp -Elevated $true @p)[-1] | Should -BeLike 'tiler: installed 1.0 *'
        Get-Content (Join-Path $p.ProgramFiles 'Tiler' 'tiler.exe') | Should -Be 'a newer daemon'
    }
}

Describe 'a machine-scope release, removed' {
    It 'takes the folder, the stamp and the exclusion out' {
        $t = NewTool; $d = NewMp; $p = Places
        $null = Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p
        $out = @(Remove-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p)
        $out[-1] | Should -Be 'tiler: removed'
        $out | Should -Contain "tiler: Defender exclusion $(Join-Path $p.ProgramFiles 'Tiler' 'tiler.exe') removed"
        Test-Path (Join-Path $p.ProgramFiles 'Tiler') | Should -BeFalse
        Test-Path (Join-Path $p.State 'tiler') | Should -BeFalse
        $d.List.Count | Should -Be 0
    }
    It 'refuses without elevation' {
        $t = NewTool; $d = NewMp; $p = Places
        @(Remove-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $false @p)[-1] | Should -Match 'run in PowerShell as administrator$'
    }
}

Describe 'doctor''s rows and the apply''s line' {
    It 'missing, then ok; the exclusion unknown without elevation, ok or missing with it' {
        $t = NewTool; $d = NewMp; $p = Places
        $q = @{ ProgramFiles = $p.ProgramFiles; State = $p.State }
        $r = @(Get-KitMachineRow -Tool $t -Mp $d.Mp -Elevated $false @q | Where-Object Name -NE 'tiler running')
        $r[0].State | Should -Be 'missing'
        $r[0].Detail | Should -Match 'run in PowerShell as administrator: kitx tiler install$'
        $r[1].State | Should -Be 'unknown'
        $null = Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p
        $row = { param($e, $m) @(Get-KitMachineRow -Tool $t -Mp $m -Elevated $e @q) }
        (& $row $false $d.Mp)[0].State | Should -Be 'ok'
        (& $row $true $d.Mp | Where-Object Name -EQ 'tiler exclusion').State | Should -Be 'ok'
        $d.List.Clear()
        (& $row $true $d.Mp | Where-Object Name -EQ 'tiler exclusion').State | Should -Be 'missing'
        (& $row $true (NewMp -Running $false).Mp | Where-Object Name -EQ 'tiler exclusion').State | Should -Be 'off'
        if ($IsWindows) { (& $row $false $d.Mp | Where-Object Name -EQ 'tiler running').State | Should -Be 'warn' }
    }
    It 'stale when a pinned file in place changed' {
        $t = NewTool; $d = NewMp; $p = Places
        $null = Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p
        Set-Content (Join-Path $p.ProgramFiles 'Tiler' 'tilerctl.exe') 'changed'
        (@(Get-KitMachineRow -Tool $t -Mp $d.Mp -ProgramFiles $p.ProgramFiles -State $p.State))[0].State | Should -Be 'stale'
    }
    It 'the apply never installs one: it says the elevated command, exit 0; the key off is off' {
        $t = NewTool; $d = NewMp; $p = Places
        $list = Join-Path (NewDir) 'windows.json'
        @{ v = 1; tools = @($t) } | ConvertTo-Json -Depth 5 | Set-Content $list
        $m = @{ Mp = $d.Mp; ProgramFiles = $p.ProgramFiles; State = $p.State }
        $out = @(Invoke-KitPkgWinRelease -Path $list -Data @{ tiler = 'on' } -Machine $m)
        $out[0] | Should -Be 'tiler: not installed: run in PowerShell as administrator: kitx tiler install'
        $out[-1] | Should -Be 0
        Test-Path $p.ProgramFiles | Should -BeFalse
        @(Invoke-KitPkgWinRelease -Path $list -Data @{ tiler = 'off' } -Machine $m)[0] | Should -Be "tiler: off: tiler isn't on"
        @(Invoke-KitPkgWinRelease -Path $list -Machine $m)[0] | Should -Be "tiler: off: tiler isn't on"
        $null = Install-KitMachineRelease -Tool $t -Mp $d.Mp -Elevated $true @p
        @(Invoke-KitPkgWinRelease -Path $list -Data @{ tiler = 'on' } -Machine $m)[0] | Should -Be 'tiler: ok'
    }
}

Describe 'doctor''s machine rows from windows.json' {
    It 'off by the key or desktop, else the rows' {
        Import-Module (Join-Path $script:root 'tools/kitx/Doctor.psm1') -Force
        $t = NewTool; $d = NewMp; $p = Places
        $list = Join-Path (NewDir) 'windows.json'
        @{ v = 1; tools = @($t) } | ConvertTo-Json -Depth 5 | Set-Content $list
        $m = @{ Mp = $d.Mp; ProgramFiles = $p.ProgramFiles; State = $p.State; Elevated = $false }
        $r = @(Get-KitMachineToolRow -Data @{ tiler = 'off' } -Path $list -Machine $m)
        $r.Count | Should -Be 1; $r[0].State | Should -Be 'off'
        @(Get-KitMachineToolRow -Data @{ tiler = 'on'; desktop = $false } -Path $list -Machine $m)[0].Detail | Should -Be 'desktop only'
        $r = @(Get-KitMachineToolRow -Data @{ tiler = 'on' } -Path $list -Machine $m)
        @($r.Name | Where-Object { $_ -ne 'tiler running' }) | Should -Be @('tiler', 'tiler exclusion')
        $r[0].State | Should -Be 'missing'
    }
}

Describe 'kitx leopardwm' {
    It 'wrong use is exit 2 with one line' {
        $null = & pwsh -NoProfile -File $script:kitx leopardwm frobnicate 2>&1; $LASTEXITCODE | Should -Be 2
        $null = & pwsh -NoProfile -File $script:kitx leopardwm 2>&1; $LASTEXITCODE | Should -Be 2
        $null = & pwsh -NoProfile -File $script:kitx leopardwm remove --dry 2>&1; $LASTEXITCODE | Should -Be 2
    }
    It 'off Windows it says it is a Windows program' -Skip:$IsWindows {
        $e = & pwsh -NoProfile -File $script:kitx leopardwm install 2>&1
        $LASTEXITCODE | Should -Be 2
        "$e" | Should -Be 'kitx: install leopardwm: it is a Windows program'
    }
    # Only on a CI runner (elevated, nothing installed): elsewhere it would take a real install out.
    It 'a remove with nothing there is one line, exit 0' -Skip:(-not ($IsWindows -and $env:CI -eq 'true')) {
        $o = @(& pwsh -NoProfile -File $script:kitx leopardwm remove 2>&1)
        $LASTEXITCODE | Should -Be 0
        $o[-1] | Should -Be 'leopardwm: removed'
    }
}

Describe 'LeopardWM''s pins' {
    BeforeAll { $script:l = (Get-Content -Raw (Join-Path $script:root 'packages/windows.json') | ConvertFrom-Json).tools | Where-Object name -EQ 'leopardwm' }
    It 'is a machine-scope tool behind the key leopardwm, its daemon pinned and the only file excluded' {
        $script:l.scope | Should -Be 'machine'
        $script:l.key | Should -Be 'leopardwm'
        $script:l.exclude | Should -Be @('leopardwm.exe')
        $script:l.files.'leopardwm.exe' | Should -Match '^[0-9a-f]{64}$'
        $script:l.files.'lwm.exe' | Should -Match '^[0-9a-f]{64}$'
    }
    It 'is upstream''s release of its version' {
        $v = [regex]::Escape($script:l.version)
        $script:l.url | Should -Match "^https://github\.com/jcardama/LeopardWM/releases/download/v$v/LeopardWM-$v-x86_64-windows\.zip$"
        $script:l.dir | Should -Be "LeopardWM-$($script:l.version)-x86_64-windows"
    }
    It 'is new enough for single_column_full_width (0.4.7), which the kit''s config sets' {
        [version]$script:l.version | Should -BeGreaterOrEqual ([version]'0.4.7')
    }
}
