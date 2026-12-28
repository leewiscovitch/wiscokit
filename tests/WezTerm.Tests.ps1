# WezTerm's pinned nightly (docs/wezterm-nightly.md): the take against a release made on disk (a mismatch, a
# missing asset, another day: each stops with one line; the pins it prints are the ones the JSON files hold the
# shape of), the per-user install of packages/windows.json's tools into throwaway folders (installed, ok, a moved
# pin, a bad sha256, a dry run, winget's package replaced, a runtime it needs), doctor's pin row, and the pins of the two files agree.
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $script:root 'tools/kitx/WezTerm.psm1') -Force
    Import-Module (Join-Path $script:root 'tools/kitx/Pkg.psm1') -Force
    $script:kitx = Join-Path $script:root 'tools/kitx.ps1'
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "wez-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null
    $script:v = '20990101-000000-deadbeef'

    function script:NewDir { $d = Join-Path $script:tmp ([guid]::NewGuid().ToString()); New-Item -ItemType Directory $d | Out-Null; $d }
    function script:Sha([string]$Path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant() }
    function script:NewZip([string]$Dir, [string]$Top, [string]$Text = 'a program') {
        # A zip with one folder holding wezterm-gui.exe (text standing in for it).
        $s = NewDir; New-Item -ItemType Directory (Join-Path $s $Top) | Out-Null
        Set-Content (Join-Path $s $Top 'wezterm-gui.exe') $Text
        $z = Join-Path $Dir 'WezTerm-windows-nightly.zip'
        Compress-Archive -Path (Join-Path $s $Top) -DestinationPath $z -Force
        $z
    }
    function script:NewRelease([string]$Day = '2099-01-02', [string]$Skip = '', [string]$BadSha = '') {
        # upstream's nightly as a JSON file whose assets are files beside it
        $d = NewDir
        $deb = Join-Path $d 'wezterm-nightly.Ubuntu22.04.deb'; Set-Content $deb 'a deb'
        $zip = NewZip $d "WezTerm-windows-$script:v"
        foreach ($f in $deb, $zip) {
            $sum = if ((Split-Path $f -Leaf) -eq $BadSha) { '0' * 64 } else { Sha $f }
            Set-Content "$f.sha256" "$sum  $(Split-Path $f -Leaf)"
        }
        $assets = foreach ($f in $deb, "$deb.sha256", $zip, "$zip.sha256") {
            if ((Split-Path $f -Leaf) -ne $Skip) { @{ name = (Split-Path $f -Leaf); updated_at = "${Day}T03:29:12Z"; browser_download_url = $f } }
        }
        $j = Join-Path $d 'release.json'
        @{ tag_name = 'nightly'; assets = @($assets) } | ConvertTo-Json -Depth 5 | Set-Content $j
        [pscustomobject]@{ Api = $j; Deb = $deb; Zip = $zip }
    }
    function script:Tool([string]$Zip, [string]$Dir = "WezTerm-windows-$script:v") {
        [pscustomobject]@{ name = 'wezterm'; url = $Zip; version = $script:v; sha256 = (Sha $Zip); dir = $Dir; into = 'WezTerm'
            exe = 'wezterm-gui.exe'; link = 'WezTerm'; path = $true; replaces = 'wez.wezterm'; needs = @(); desktop = $true; why = 'the tests' }
    }
    function script:Places {
        $p = NewDir
        @{ Programs = (Join-Path $p 'Programs'); State = (Join-Path $p 'pkg'); StartMenu = ''; Replaced = (Join-Path $p 'ProgramFiles/WezTerm'); System = (Join-Path $p 'System32'); NoUserPath = $true; Winget = '' }
    }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'kitx wezterm take' {
    It 'downloads the two files, checks them, and prints the pins and the release line' {
        $r = NewRelease
        $out = NewDir
        $t = Invoke-KitWezTermTake -Date '2099-01-02' -Out $out -Api $r.Api
        $t.Version | Should -Be $script:v
        $t.Tag | Should -Be "wezterm-$script:v"
        $t.Linux.sha256 | Should -Be (Sha $r.Deb)
        $t.Linux.url | Should -Be "https://github.com/leewiscovitch/wiscokit/releases/download/wezterm-$script:v/wezterm-nightly.Ubuntu22.04.deb"
        $t.Linux.into | Should -Be 'deb'
        $t.Windows.sha256 | Should -Be (Sha $r.Zip)
        $t.Windows.dir | Should -Be "WezTerm-windows-$script:v"
        ($t.Lines -join "`n") | Should -Match "gh release create wezterm-$script:v --repo leewiscovitch/wiscokit"
        foreach ($n in Get-KitWezAssetName) { Join-Path $out $n | Should -Exist; Join-Path $out "$n.sha256" | Should -Exist }
    }
    It 'prints a linux.json release that holds against the schema' {
        $r = NewRelease
        $t = Invoke-KitWezTermTake -Date '2099-01-02' -Out (NewDir) -Api $r.Api
        $j = Get-Content -Raw (Join-Path $script:root 'packages/linux.json') | ConvertFrom-Json
        ($j.tools | Where-Object name -EQ 'wezterm').release = [pscustomobject]$t.Linux
        $j | ConvertTo-Json -Depth 10 | Test-Json -SchemaFile (Join-Path $script:root 'packages/linux.schema.json') | Should -BeTrue
    }
    It 'stops when a file doesn''t match upstream''s .sha256' {
        $r = NewRelease -BadSha 'WezTerm-windows-nightly.zip'
        { Invoke-KitWezTermTake -Date '2099-01-02' -Out (NewDir) -Api $r.Api } | Should -Throw '*WezTerm-windows-nightly.zip: its sha256 is*upstream''s .sha256 says 0000*'
    }
    It 'stops when an asset is missing' {
        $r = NewRelease -Skip 'wezterm-nightly.Ubuntu22.04.deb.sha256'
        { Invoke-KitWezTermTake -Date '2099-01-02' -Out (NewDir) -Api $r.Api } | Should -Throw "*upstream's nightly has no wezterm-nightly.Ubuntu22.04.deb.sha256"
    }
    It 'stops when upstream''s build is of another day' {
        $r = NewRelease -Day '2099-01-03'
        { Invoke-KitWezTermTake -Date '2099-01-02' -Out (NewDir) -Api $r.Api } | Should -Throw '*is of 2099-01-03, not 2099-01-02*'
    }
    It 'says it in one line from kitx, exit 1; a bad date is exit 2' {
        $r = NewRelease -Day '2099-01-03'
        $saved = $env:KIT_WEZTERM_API
        try {
            $env:KIT_WEZTERM_API = $r.Api
            $o = @(& pwsh -NoProfile -File $script:kitx wezterm take 2099-01-02 --dir (NewDir) 2>&1 | ForEach-Object { "$_" })
            $LASTEXITCODE | Should -Be 1
            $o | Should -HaveCount 1
            $o[0] | Should -Match '^kitx: take the nightly: upstream''s \S+ is of 2099-01-03, not 2099-01-02'
            $null = & pwsh -NoProfile -File $script:kitx wezterm take 20990102 2>&1
            $LASTEXITCODE | Should -Be 2
        } finally { $env:KIT_WEZTERM_API = $saved }
    }
}

Describe 'the kit''s own Windows releases, per user' {
    It 'installs, then is ok, and a moved pin installs again' {
        $p = Places; $z = NewZip (NewDir) "WezTerm-windows-$script:v" 'first'
        $o = @(Install-KitWinRelease -Tool (Tool $z) @p)
        $o[-1] | Should -Be "wezterm: installed $script:v"
        Join-Path $p.Programs 'WezTerm/wezterm-gui.exe' | Should -FileContentMatch 'first'
        Get-Content (Join-Path $p.State 'wezterm') | Should -Be (Sha $z)
        @(Install-KitWinRelease -Tool (Tool $z) @p) | Should -Be @('wezterm: ok')
        $z2 = NewZip (NewDir) "WezTerm-windows-$script:v" 'second'
        @(Install-KitWinRelease -Tool (Tool $z2) @p)[-1] | Should -Be "wezterm: installed $script:v"
        Join-Path $p.Programs 'WezTerm/wezterm-gui.exe' | Should -FileContentMatch 'second'
    }
    It 'unpacks nothing when the download''s sha256 isn''t the pin''s' {
        $p = Places; $z = NewZip (NewDir) "WezTerm-windows-$script:v"
        $t = Tool $z; $t.sha256 = '1' * 64
        @(Install-KitWinRelease -Tool $t @p)[-1] | Should -Match "^wezterm: couldn't: the download's sha256 is [0-9a-f]{64}, the pin says 1111"
        Join-Path $p.Programs 'WezTerm' | Should -Not -Exist
        Join-Path $p.State 'wezterm' | Should -Not -Exist
    }
    It 'says when the zip hasn''t the pin''s folder' {
        $p = Places; $z = NewZip (NewDir) 'WezTerm-windows-other'
        @(Install-KitWinRelease -Tool (Tool $z) @p)[-1] | Should -Match "^wezterm: couldn't: no WezTerm-windows-$script:v/wezterm-gui.exe in "
    }
    It 'a dry run says what it would do and makes nothing' {
        $p = Places; $z = NewZip (NewDir) "WezTerm-windows-$script:v"
        @(Install-KitWinRelease -Tool (Tool $z) -Dry @p) | Should -Be @("wezterm: would install $script:v")
        $p.Programs | Should -Not -Exist
    }
    Context 'winget''s stable WezTerm there' {
        BeforeAll {
            $script:saved = @{}
            foreach ($k in 'FAKE_WINGET_STATE', 'FAKE_WINGET_FAIL', 'FAKE_WINGET_DIR') { $script:saved[$k] = [Environment]::GetEnvironmentVariable($k) }
            $script:fake = Join-Path $PSScriptRoot 'fixtures/packages/fake-winget.ps1'
        }
        AfterAll { foreach ($k in $script:saved.Keys) { [Environment]::SetEnvironmentVariable($k, $script:saved[$k]) } }
        BeforeEach {
            $script:p = Places; $script:p.Winget = $script:fake
            New-Item -ItemType Directory -Force $script:p.Replaced | Out-Null
            Set-Content (Join-Path $script:p.Replaced 'wezterm-gui.exe') 'stable'
            $env:FAKE_WINGET_STATE = Join-Path $script:tmp "$([guid]::NewGuid()).txt"
            Set-Content $env:FAKE_WINGET_STATE 'wez.wezterm'
            $env:FAKE_WINGET_DIR = $script:p.Replaced; $env:FAKE_WINGET_FAIL = ''
        }
        It 'uninstalls it first, says so, then installs' {
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            $o = @(Install-KitWinRelease -Tool (Tool $z) @script:p)
            $o | Should -Contain 'wezterm: removed winget''s wez.wezterm'
            $o[-1] | Should -Be "wezterm: installed $script:v"
            $script:p.Replaced | Should -Not -Exist
            @(Get-Content $env:FAKE_WINGET_STATE | Where-Object { $_ }) | Should -BeNullOrEmpty
        }
        It 'a dry run names the uninstall too' {
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            @(Install-KitWinRelease -Tool (Tool $z) -Dry @script:p) |
                Should -Be @('wezterm: would uninstall winget''s wez.wezterm (the kit''s build replaces it)', "wezterm: would install $script:v")
            $script:p.Replaced | Should -Exist
        }
        It 'stops before installing when the uninstall fails' {
            $env:FAKE_WINGET_FAIL = 'wez.wezterm'
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            @(Install-KitWinRelease -Tool (Tool $z) @script:p)[-1] | Should -Match "^wezterm: couldn't: winget uninstall wez.wezterm exited "
            Join-Path $script:p.Programs 'WezTerm' | Should -Not -Exist
        }
    }
    Context 'a runtime it needs' {
        BeforeAll {
            $script:saved2 = @{}
            foreach ($k in 'FAKE_WINGET_STATE', 'FAKE_WINGET_FAIL', 'FAKE_WINGET_DIR') { $script:saved2[$k] = [Environment]::GetEnvironmentVariable($k) }
            $script:fake = Join-Path $PSScriptRoot 'fixtures/packages/fake-winget.ps1'
            $script:vc = 'Microsoft.VCRedist.2015+.x64'
            function script:NeedTool([string]$Zip) {
                $t = Tool $Zip; $t.replaces = $null
                $t.needs = @([pscustomobject]@{ id = $script:vc; file = 'vcruntime140.dll' }); $t
            }
        }
        AfterAll { foreach ($k in $script:saved2.Keys) { [Environment]::SetEnvironmentVariable($k, $script:saved2[$k]) } }
        BeforeEach {
            $script:p = Places; $script:p.Winget = $script:fake
            $env:FAKE_WINGET_STATE = Join-Path $script:tmp "$([guid]::NewGuid()).txt"
            Set-Content $env:FAKE_WINGET_STATE -Value @()
            $env:FAKE_WINGET_DIR = ''; $env:FAKE_WINGET_FAIL = ''
        }
        It 'installs a missing one by winget first, then the program' {
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            $o = @(Install-KitWinRelease -Tool (NeedTool $z) @script:p)
            $o | Should -Contain "wezterm: installed winget's $script:vc"
            $o[-1] | Should -Be "wezterm: installed $script:v"
            Get-Content $env:FAKE_WINGET_STATE | Should -Contain $script:vc
        }
        It 'installs it when the program is there already and the runtime isn''t' {
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            $t = NeedTool $z; $t.needs = @()
            @(Install-KitWinRelease -Tool $t @script:p)[-1] | Should -Be "wezterm: installed $script:v"
            $o = @(Install-KitWinRelease -Tool (NeedTool $z) @script:p)
            $o | Should -Contain "wezterm: installed winget's $script:vc"
            $o[-1] | Should -Be 'wezterm: ok'
        }
        It 'is ok when the runtime''s file is there, without asking winget' {
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            New-Item -ItemType Directory -Force $script:p.System | Out-Null
            Set-Content (Join-Path $script:p.System 'vcruntime140.dll') 'a dll'
            $o = @(Install-KitWinRelease -Tool (NeedTool $z) @script:p)
            $o | Should -Not -Contain "wezterm: installed winget's $script:vc"
            $o[-1] | Should -Be "wezterm: installed $script:v"
        }
        It 'a dry run names it' {
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            @(Install-KitWinRelease -Tool (NeedTool $z) -Dry @script:p) |
                Should -Be @("wezterm: would install winget's $script:vc (wezterm needs it)", "wezterm: would install $script:v")
        }
        It 'stops before unpacking when its install fails' {
            $env:FAKE_WINGET_FAIL = $script:vc
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            @(Install-KitWinRelease -Tool (NeedTool $z) @script:p)[-1] | Should -Match "^wezterm: couldn't: winget install $([regex]::Escape($script:vc)) exited "
            Join-Path $script:p.Programs 'WezTerm' | Should -Not -Exist
        }
        It 'stops when winget isn''t here to install it' {
            $script:p.Winget = ''
            $z = NewZip (NewDir) "WezTerm-windows-$script:v"
            @(Install-KitWinRelease -Tool (NeedTool $z) @script:p)[-1] |
                Should -Be "wezterm: couldn't: it needs winget's $script:vc (no vcruntime140.dll) and winget isn't here to install it"
        }
    }
    It 'Invoke-KitPkgWinRelease: desktop off is off; a couldn''t is exit 1' {
        $p = Places; $z = NewZip (NewDir) "WezTerm-windows-$script:v"
        $f = Join-Path (NewDir) 'windows.json'
        $t = Tool $z; $t.sha256 = '2' * 64
        @{ v = 1; tools = @($t) } | ConvertTo-Json -Depth 5 | Set-Content $f
        $o = @(Invoke-KitPkgWinRelease -Desktop $false -Path $f -Options $p)
        $o | Should -Be @('wezterm: off: desktop only', 0)
        $o = @(Invoke-KitPkgWinRelease -Path $f -Options $p)
        $o[-1] | Should -Be 1
    }
}

Describe 'the pins' {
    BeforeAll {
        $script:linux = Get-Content -Raw (Join-Path $script:root 'packages/linux.json') | ConvertFrom-Json
        $script:win = Get-Content -Raw (Join-Path $script:root 'packages/windows.json') | ConvertFrom-Json
    }
    It 'windows.json holds against its schema' {
        Get-Content -Raw (Join-Path $script:root 'packages/windows.json') |
            Test-Json -SchemaFile (Join-Path $script:root 'packages/windows.schema.json') | Should -BeTrue
    }
    It 'each per-user Windows release is a linux.json tool with no winget id, of the same version' {
        foreach ($t in @($script:win.tools | Where-Object scope -EQ 'user')) {
            $l = $script:linux.tools | Where-Object name -EQ $t.name
            $l | Should -Not -BeNullOrEmpty -Because $t.name
            $l.winget | Should -BeNullOrEmpty
            $l.release.version | Should -Be $t.version
            $t.dir | Should -BeLike "*$($t.version)"
        }
    }
    It 'WezTerm''s two pins are assets of one release of this repository, tagged by the version' {
        $w = $script:win.tools | Where-Object name -EQ 'wezterm'
        $l = ($script:linux.tools | Where-Object name -EQ 'wezterm').release
        foreach ($u in $w.url, $l.url) { $u | Should -Match "^https://github\.com/leewiscovitch/wiscokit/releases/download/wezterm-$([regex]::Escape($w.version))/" }
        ($script:linux.tools | Where-Object name -EQ 'wezterm').pin | Should -BeTrue
    }
    It 'doctor warns when the WezTerm found isn''t the pin''s' -Skip:(-not $IsLinux) {
        $d = NewDir
        Set-Content (Join-Path $d 'wezterm') "#!/bin/sh`necho 'wezterm 20240203-110809-5046fc22'"
        & chmod +x (Join-Path $d 'wezterm')
        $saved = $env:PATH
        try {
            $env:PATH = "$d$([IO.Path]::PathSeparator)$saved"
            $row = Get-KitToolRow -Data @{ desktop = $true } | Where-Object Name -EQ 'tool wezterm'
            $row.State | Should -Be 'warn'
            $row.Detail | Should -Match "^wezterm 20240203-110809-5046fc22, the kit's pin is \d{8}-\d{6}-[0-9a-f]{8}: kitx pkg"
            $pin = ($script:linux.tools | Where-Object name -EQ 'wezterm').release.version
            Set-Content (Join-Path $d 'wezterm') "#!/bin/sh`necho 'wezterm $pin'"
            (Get-KitToolRow -Data @{ desktop = $true } | Where-Object Name -EQ 'tool wezterm').State | Should -Be 'ok'
        } finally { $env:PATH = $saved }
    }
}
