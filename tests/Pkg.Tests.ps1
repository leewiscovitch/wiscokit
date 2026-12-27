# The package files and kitx pkg: the files parse and agree, the chezmoi script renders the same list as kitx,
# tools/pkg-linux.sh on fixture lists in throwaway homes (dry, an apt failure, a bad sha256, no network then the
# network back), and the Windows path against a stand-in winget (configure, the policy's refusal, the fallback).
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:pk = Join-Path $script:root 'packages'
    $script:fx = Join-Path $PSScriptRoot 'fixtures/packages'
    Import-Module (Join-Path $script:root 'tools/kitx/Pkg.psm1') -Force
    $script:tmp = Join-Path ([IO.Path]::GetTempPath()) "pkg-$([guid]::NewGuid())"
    New-Item -ItemType Directory $script:tmp | Out-Null
    $script:linux = Get-Content -Raw (Join-Path $script:pk 'linux.json') | ConvertFrom-Json
    $script:dsc = @(Get-KitWingetId (Join-Path $script:pk 'windows.dsc.yaml'))
    $script:dscSecrets = @(Get-KitWingetId (Join-Path $script:pk 'windows-secrets.dsc.yaml'))
    $script:shown = @{}
    foreach ($l in Get-Content (Join-Path $script:fx 'winget-show.txt')) {
        if ($l -match '^([^#\s]\S*) \| .* \[(\S+)\]$') { $script:shown[$Matches[1]] = $Matches[2] }
    }

    function script:Installer([string[]]$List, [hashtable]$Env = @{}) {
        # tools/pkg-linux.sh on a throwaway home; returns the exit code, the lines and the home.
        $h = if ($Env.ContainsKey('HOME')) { $Env.HOME } else { Join-Path $script:tmp ([guid]::NewGuid().ToString()) }
        New-Item -ItemType Directory $h -Force | Out-Null
        $saved = @{}
        $all = @{ HOME = $h; KIT_PKG_DRY = $null; KIT_SUDO = $null; HTTPS_PROXY = $null }
        foreach ($k in $Env.Keys) { $all[$k] = $Env[$k] }
        foreach ($k in $all.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $all[$k]) }
        # curl reads the lower-case name too (a hashtable can't hold both): it follows the upper-case one here
        $savedLower = [Environment]::GetEnvironmentVariable('https_proxy')
        [Environment]::SetEnvironmentVariable('https_proxy', $all['HTTPS_PROXY'])
        try {
            $out = @($List | & /bin/sh (Join-Path $script:root 'tools/pkg-linux.sh') 2>&1 | ForEach-Object { "$_" })
            [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out; Home = $h }
        } finally {
            foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
            [Environment]::SetEnvironmentVariable('https_proxy', $savedLower)
        }
    }
    function script:LocalRelease([string]$Name) {
        # A tar.gz with one program in it, served as file:// (no network): its rel line and sha256.
        $d = Join-Path $script:tmp "rel-$([guid]::NewGuid())"; New-Item -ItemType Directory "$d/pkg" | Out-Null
        Set-Content "$d/pkg/$Name" "#!/bin/sh`necho '$Name 1.2.3'"
        & tar -czf "$d/$Name.tar.gz" -C $d pkg
        $sha = (Get-FileHash -Algorithm SHA256 "$d/$Name.tar.gz").Hash.ToLowerInvariant()
        [pscustomobject]@{ Line = "rel $Name bin file://$d/$Name.tar.gz $sha 1.2.3 pkg/$Name $Name"; Sha = $sha; Url = "file://$d/$Name.tar.gz" }
    }
}
AfterAll { Remove-Item -Recurse -Force $script:tmp -ErrorAction SilentlyContinue }

Describe 'the package files' {
    It 'parse' {
        foreach ($f in 'linux.json', 'linux.schema.json', 'vscode-extensions.json') {
            { Get-Content -Raw (Join-Path $script:pk $f) | ConvertFrom-Json } | Should -Not -Throw
        }
        foreach ($f in 'windows.dsc.yaml', 'windows-secrets.dsc.yaml') {
            $t = (Get-Content -Raw (Join-Path $script:pk $f)) -replace "`r", ''  # a Windows checkout has CRLF
            $t | Should -Match '(?m)^\$schema: https://raw\.githubusercontent\.com/PowerShell/DSC/main/schemas/2023/08/config/document\.json$'
            $t | Should -Match '(?m)^    processor: dscv3$'
            $n = ([regex]::Matches($t, '(?m)^  - name: ')).Count
            ([regex]::Matches($t, '(?m)^    type: Microsoft\.WinGet/Package$')).Count | Should -Be $n
            ([regex]::Matches($t, '(?m)^      source: winget$')).Count | Should -Be $n
            @(Get-KitWingetId (Join-Path $script:pk $f)).Count | Should -Be $n
        }
    }
    It 'linux.json holds against its schema' {
        Get-Content -Raw (Join-Path $script:pk 'linux.json') |
            Test-Json -SchemaFile (Join-Path $script:pk 'linux.schema.json') | Should -BeTrue
    }
    It 'the schema refuses a tool with both apt and a release' {
        $bad = '{"v":1,"tools":[{"name":"x","apt":"x","release":{"url":"https://a","version":"1","sha256":"' + ('0' * 64) + '","bin":"x","into":"bin"},"desktop":false,"cmd":["x"],"winget":null,"why":"both set, wrong"}]}'
        $bad | Test-Json -SchemaFile (Join-Path $script:pk 'linux.schema.json') -ErrorAction SilentlyContinue | Should -BeFalse
    }
    It 'every release has a 64-hex sha256 and an https url' {
        foreach ($t in $script:linux.tools | Where-Object release) {
            $t.release.sha256 | Should -Match '^[0-9a-f]{64}$'
            $t.release.url | Should -Match '^https://'
        }
    }
    It 'names are unique, and no field holds a space (the installer splits on spaces)' {
        $names = @($script:linux.tools.name); ($names | Sort-Object -Unique).Count | Should -Be $names.Count
        foreach ($t in $script:linux.tools) {
            $vals = @($t.name, $t.apt) + @($t.cmd)
            if ($t.release) { $vals += @($t.release.url, $t.release.version, $t.release.bin) }
            foreach ($v in $vals | Where-Object { $_ }) { $v | Should -Not -Match '\s' }
        }
    }
    It 'every winget id appears once across the two files' {
        $all = $script:dsc + $script:dscSecrets
        ($all | Sort-Object -Unique).Count | Should -Be $all.Count
    }
    It 'every winget id is spelled as winget show prints it (the fixture)' {
        foreach ($i in $script:dsc + $script:dscSecrets) {
            $script:shown.ContainsKey($i) | Should -BeTrue -Because "$i is in the fixture"
            $script:shown[$i] | Should -BeExactly $i
        }
    }
    It 'the fixture still matches winget (where winget is)' -Skip:(-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        foreach ($i in $script:dsc + $script:dscSecrets) {
            $o = winget show --id $i -e --source winget --accept-source-agreements --disable-interactivity 2>&1 | Out-String
            $o | Should -Match ([regex]::Escape("[$i]"))
        }
    }
    It 'linux.json and windows.dsc.yaml name the same tools; the secrets tools are windows-secrets.dsc.yaml''s' {
        $secrets = @($script:linux.tools | Where-Object { $_.PSObject.Properties['secrets'] -and $_.secrets })
        $linked = @($script:linux.tools | Where-Object { $_.winget -and $_ -notin $secrets } | ForEach-Object winget)
        ($linked | Sort-Object) | Should -Be ($script:dsc | Sort-Object)
        (@($secrets | ForEach-Object winget) | Sort-Object) | Should -Be ($script:dscSecrets | Sort-Object)
    }
    It 'the Linux list leaves the secrets tools off with secrets off' {
        $off = @(Get-KitLinuxList -Desktop $true -Secrets $false)
        $off | Should -Contain 'off bw secrets is off'
        $on = @(Get-KitLinuxList -Desktop $true -Secrets $true)
        @($on | Where-Object { $_ -like 'rel bw bin *' }).Count | Should -Be 1
    }
    It 'every VS Code extension has an id, a where and a why' {
        $e = (Get-Content -Raw (Join-Path $script:pk 'vscode-extensions.json') | ConvertFrom-Json).extensions
        foreach ($x in $e) {
            $x.id | Should -Match '^[a-z0-9-]+\.[a-z0-9-]+$'
            $x.where | Should -BeIn 'ui', 'workspace'
            $x.why | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'the chezmoi script' -Skip:(-not $IsLinux) {
    BeforeAll {
        $script:cz = if ($env:KIT_CHEZMOI) { $env:KIT_CHEZMOI } else { (Get-Command chezmoi -ErrorAction Stop).Source }
        function script:Render([string]$Fixture, [string[]]$Replace = @()) {
            $lines = Get-Content (Join-Path $PSScriptRoot "fixtures/data/$Fixture.toml")
            for ($i = 0; $i -lt $Replace.Count; $i += 2) { $lines = $lines -replace $Replace[$i], $Replace[$i + 1] }
            $c = Join-Path $script:tmp "$([guid]::NewGuid()).toml"; Set-Content $c $lines
            $t = Join-Path $script:root 'home/.chezmoiscripts/run_onchange_after_packages.sh.tmpl'
            @(& $script:cz --source $script:root --config $c execute-template --no-tty --file $t 2>&1 | ForEach-Object { "$_" })
        }
    }
    It 'renders the same list as kitx (desktop <D>, secrets <S>)' -ForEach @(
        @{ D = $true; S = 'off' }, @{ D = $false; S = 'off' }, @{ D = $true; S = 'bitwarden' }) {
        $out = Render 'homelab' @('skip = \["packages"\]', 'skip = []', 'desktop = true', "desktop = $("$D".ToLower())",
            'secrets = "off"', "secrets = `"$S`"")
        $i = [array]::IndexOf($out, "exec sh '$((Join-Path $script:root 'tools/pkg-linux.sh'))' <<'KIT_LIST'")
        $i | Should -BeGreaterThan 0
        $list = $out[($i + 1)..($out.Count - 2)]
        $out[-1] | Should -Be 'KIT_LIST'
        $list | Should -Be @(Get-KitLinuxList -Desktop $D -Secrets ($S -eq 'bitwarden'))
    }
    It 'carries the installer''s sha256, so a change to it runs the script again' {
        $out = Render 'default' @('skip = \["packages"\]', 'skip = []')
        $sha = (Get-FileHash -Algorithm SHA256 (Join-Path $script:root 'tools/pkg-linux.sh')).Hash.ToLowerInvariant()
        $out | Should -Contain "# installer sha256 $sha"
    }
    It 'is empty with skip holding packages' {
        (Render 'default') -join '' | Should -BeNullOrEmpty
    }
}

Describe 'tools/pkg-linux.sh' -Skip:(-not $IsLinux) {
    It 'a dry run says what it would do and changes nothing' {
        $r = LocalRelease 'kitdemo'
        $s = Installer @('apt nosuch kit-no-such-package-xyz kit-no-such-cmd', $r.Line, 'off big desktop only') @{ KIT_PKG_DRY = '1' }
        $s.Code | Should -Be 0
        $s.Out | Should -Contain 'nosuch: would install (apt)'
        $s.Out | Should -Contain 'kitdemo: would install 1.2.3 (bin)'
        $s.Out | Should -Contain 'big: off: desktop only'
        @(Get-ChildItem -Force -Recurse $s.Home).Count | Should -Be 0
    }
    It 'adds curl to the apt install when a release needs it and there is none' {
        # a bare server image: every program of /usr/bin but curl, and a dpkg-query that knows no package
        $bin = Join-Path $script:tmp "nocurl-$([guid]::NewGuid())"; New-Item -ItemType Directory $bin | Out-Null
        & /bin/sh -c 'ln -s /usr/bin/* "$1" && rm "$1/curl" "$1/dpkg-query" && printf "#!/bin/sh\nexit 1\n" > "$1/dpkg-query" && chmod +x "$1/dpkg-query"' sh $bin
        $r = LocalRelease 'kitdemo'
        $s = Installer @($r.Line) @{ KIT_PKG_DRY = '1'; PATH = $bin }
        $s.Code | Should -Be 0
        $s.Out | Should -Contain 'curl: would install (apt)'
        $s.Out | Should -Contain 'kitdemo: would install 1.2.3 (bin)'
    }
    It 'adds unzip to the apt install when a release is a zip and there is none' {
        $bin = Join-Path $script:tmp "nounzip-$([guid]::NewGuid())"; New-Item -ItemType Directory $bin | Out-Null
        & /bin/sh -c 'ln -s /usr/bin/* "$1" && rm -f "$1/unzip" "$1/dpkg-query" && printf "#!/bin/sh\nexit 1\n" > "$1/dpkg-query" && chmod +x "$1/dpkg-query"' sh $bin
        $line = "rel kitzip bin file:///nowhere/kitzip.zip $('0' * 64) 1.0 kitzip kitzip"
        $s = Installer @($line) @{ KIT_PKG_DRY = '1'; PATH = $bin }
        $s.Code | Should -Be 0
        $s.Out | Should -Contain 'unzip: would install (apt)'
    }
    It 'installs a release into ~/.local/bin, stamps it, and says ok the second time' {
        $r = LocalRelease 'kitdemo'
        $h = Join-Path $script:tmp ([guid]::NewGuid().ToString())
        $s = Installer @($r.Line) @{ HOME = $h }
        $s.Code | Should -Be 0
        $s.Out | Should -Contain 'kitdemo: installed 1.2.3'
        Test-Path (Join-Path $h '.local/bin/kitdemo') | Should -BeTrue
        Get-Content (Join-Path $h '.local/share/wiscokit/pkg/kitdemo') | Should -Be $r.Sha
        $s2 = Installer @($r.Line) @{ HOME = $h }
        $s2.Out | Should -Be @('kitdemo: ok')
    }
    It 'a font archive: only the files its glob names land, and a second run is ok' {
        $d = Join-Path $script:tmp "font-$([guid]::NewGuid())"; New-Item -ItemType Directory $d | Out-Null
        foreach ($f in 'DemoFont-Regular.ttf', 'DemoFont-Bold.ttf', 'DemoFontPropo-Regular.ttf', 'README.md') { Set-Content (Join-Path $d $f) $f }
        & tar -cJf "$d/demo.tar.xz" -C $d DemoFont-Regular.ttf DemoFont-Bold.ttf DemoFontPropo-Regular.ttf README.md
        $sha = (Get-FileHash -Algorithm SHA256 "$d/demo.tar.xz").Hash.ToLowerInvariant()
        $line = "rel demofont fonts file://$d/demo.tar.xz $sha 1.0 DemoFont-*.ttf -"
        $s = Installer @($line)
        $s.Out | Should -Contain 'demofont: installed 1.0'
        @(Get-ChildItem (Join-Path $s.Home '.local/share/fonts/wiscokit/demofont') -Name | Sort-Object) | Should -Be @('DemoFont-Bold.ttf', 'DemoFont-Regular.ttf')
        (Installer @($line) @{ HOME = $s.Home }).Out | Should -Be @('demofont: ok')
    }
    It 'an archive that won''t unpack says tar''s own cause' {
        $d = Join-Path $script:tmp "bad-$([guid]::NewGuid())"; New-Item -ItemType Directory $d | Out-Null
        Set-Content "$d/broken.tar.gz" 'not gzip at all'
        $sha = (Get-FileHash -Algorithm SHA256 "$d/broken.tar.gz").Hash.ToLowerInvariant()
        $s = Installer @("rel broken bin file://$d/broken.tar.gz $sha 1.0 pkg/broken broken")
        $s.Code | Should -Be 1
        $s.Out | Should -Match "^broken: couldn't: unpack broken\.tar\.gz: (gzip|tar): "
    }
    It 'refuses a download whose sha256 isn''t the pin''s, and installs nothing' {
        $r = LocalRelease 'kitdemo'
        $s = Installer @($r.Line.Replace($r.Sha, ('0' * 64)))
        $s.Code | Should -Be 1
        $s.Out | Should -Match "^kitdemo: couldn't: the download's sha256 is $($r.Sha), the pin says 0{64}$"
        Test-Path (Join-Path $s.Home '.local/bin/kitdemo') | Should -BeFalse
    }
    It 'says what apt couldn''t do, and exits 1' {
        $fake = Join-Path $script:tmp 'fake-sudo'
        Set-Content $fake "#!/bin/sh`necho 'E: Unable to locate package kit-no-such-package-xyz'`nexit 100"
        & chmod +x $fake
        $s = Installer @('apt nosuch kit-no-such-package-xyz kit-no-such-cmd') @{ KIT_SUDO = $fake }
        $s.Code | Should -Be 1
        $s.Out | Should -Contain "nosuch: couldn't: apt-get: E: Unable to locate package kit-no-such-package-xyz"
    }
    It 'leaves a tool a site installed alone' {
        $s = Installer @('apt shell kit-no-such-package-xyz sh')
        $s.Code | Should -Be 0
        $s.Out | Should -Match '^shell: ok: not the kit''s \(/.*sh\)$'
    }
    It 'stops on a line it doesn''t know, with exit 2' {
        $s = Installer @('get x y')
        $s.Code | Should -Be 2
        $s.Out | Should -Match "^wiscokit: pkg: read the list: no kind 'get'$"
    }
    It 'with no network: couldn''t, exit 1; the network back: installed' -Tag 'network' {
        $line = 'rel fzf bin https://github.com/junegunn/fzf/releases/download/v0.67.0/fzf-0.67.0-linux_amd64.tar.gz 4be08018ca37b32518c608741933ea335a406de3558242b60619e98f25be2be1 0.67.0 fzf fzf-kit-test'
        $h = Join-Path $script:tmp ([guid]::NewGuid().ToString())
        $s = Installer @($line) @{ HOME = $h; HTTPS_PROXY = 'http://127.0.0.1:9' }
        $s.Code | Should -Be 1
        $s.Out | Should -Match "^fzf: couldn't: download https://github\.com/.*"
        $s2 = Installer @($line) @{ HOME = $h }
        $s2.Code | Should -Be 0
        $s2.Out | Should -Contain 'fzf: installed 0.67.0'
        & (Join-Path $h '.local/bin/fzf') --version | Should -Match '^0\.67\.0'
    }
}

Describe 'kitx pkg on Windows, against a stand-in winget' {
    BeforeAll {
        $script:saved = @{}
        foreach ($k in 'KIT_WINGET', 'FAKE_WINGET_STATE', 'FAKE_WINGET_CONFIGURE', 'FAKE_WINGET_FAIL') { $script:saved[$k] = [Environment]::GetEnvironmentVariable($k) }
        $env:KIT_WINGET = Join-Path $script:fx 'fake-winget.ps1'
        $script:yaml = Join-Path $script:pk 'windows.dsc.yaml'
        function script:Run([string]$Configure, [string[]]$Have = @(), [string]$Fail = '', [switch]$Dry) {
            $env:FAKE_WINGET_STATE = Join-Path $script:tmp "$([guid]::NewGuid()).txt"
            Set-Content $env:FAKE_WINGET_STATE $Have
            $env:FAKE_WINGET_CONFIGURE = $Configure; $env:FAKE_WINGET_FAIL = $Fail
            $out = @(Invoke-KitPkgWindows -Dry:$Dry -Files @($script:yaml))
            [pscustomobject]@{ Code = $out[-1]; Out = @($out[0..($out.Count - 2)]); State = @(Get-Content $env:FAKE_WINGET_STATE | Where-Object { $_ }) }
        }
    }
    AfterAll { foreach ($k in $script:saved.Keys) { [Environment]::SetEnvironmentVariable($k, $script:saved[$k]) } }

    It 'a dry run says what it would do and installs nothing' {
        $r = Run 'ok' @('Git.Git') -Dry
        $r.Code | Should -Be 0
        $r.Out | Should -Contain 'Git.Git: ok'
        $r.Out | Should -Contain 'Microsoft.PowerShell: would install'
        $r.State | Should -Be @('Git.Git')
    }
    It 'installs by winget configure, a line a package' {
        $r = Run 'ok' @('Git.Git')
        $r.Code | Should -Be 0
        $r.Out | Should -Contain 'Git.Git: ok'
        $r.Out | Should -Contain 'sharkdp.bat: installed'
        $r.Out | Should -Not -Match 'configure is off'
    }
    It 'falls back to winget install, and says so, when <Name>' -ForEach @(
        @{ Name = 'a policy switches configure off'; C = 'policy'; Want = 'disabled by Group Policy' }
        @{ Name = 'configure is not enabled yet'; C = 'off'; Want = 'Configuration is not enabled' }
    ) {
        $r = Run $C
        $r.Code | Should -Be 0
        $r.Out[0] | Should -Match "^kitx: pkg: winget configure is off \(.*$([regex]::Escape($Want)).*\): installing one package at a time$"
        $r.Out | Should -Contain 'Microsoft.PowerShell: installed'
        $r.State.Count | Should -Be $script:dsc.Count
    }
    It 'says which package couldn''t, with winget''s cause, and exits 1' {
        $r = Run 'policy' -Fail 'sharkdp.fd'
        $r.Code | Should -Be 1
        $r.Out | Should -Contain "sharkdp.fd: couldn't: winget install exited -1978335226: Installer failed with exit code: 1603"
        $r.Out | Should -Contain 'sharkdp.bat: installed'
    }
    It 'a second run after a failed one completes it' {
        $r = Run 'ok' -Fail 'sharkdp.fd'
        $r.Code | Should -Be 1
        $r.Out | Should -Contain "sharkdp.fd: couldn't: winget configure exited -1978286075"
        $env:FAKE_WINGET_FAIL = ''
        $out = @(Invoke-KitPkgWindows -Files @($script:yaml))
        $out[-1] | Should -Be 0
        $out | Should -Contain 'sharkdp.fd: installed'
        $out | Should -Contain 'sharkdp.bat: ok'
    }
}
