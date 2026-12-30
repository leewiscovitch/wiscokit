#!/usr/bin/env pwsh
# kitx: the kit's tool. `kitx --help` lists the commands.
param([Parameter(Position = 0)][string]$Command, [Parameter(ValueFromRemainingArguments)][string[]]$Rest = @())
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Common.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Scan.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Doctor.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Status.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Pkg.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Wt.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Console.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Keys.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Sign.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'WezTerm.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'kitx' 'Machine.psm1') -Force

$usage = @'
usage: kitx <command> [args]
  scan [--staged] [--messages <range>] [--self-test] [paths...]   look for values of a site (exit 1 on a hit)
  doctor [--json]      what the kit relies on, a row each (exit 1 when one is missing or stale)
  status               what changed since the last apply, and who changed it
  pkg [--dry] [vscode] the kit's packages, or VS Code's extensions (exit 1 when one couldn't be installed)
  wt-actions [--dry] [--remove] [--path <settings.json>]   Shift+Enter in Windows Terminal sends Esc+Enter
  wt-profiles [--dry] [--remove] [--path <settings.json>]  Windows Terminal: the kit's four PowerShells, 7 the default
  console [--dry] [--remove]   the plain console as Windows' default terminal, for LeopardWM (docs/leopardwm.md)
  keys render [--dry] | check | show [<app>] [--all] | step <app> [<n>]   the cheat sheet (docs/keyboard-first.md)
  sign [--thumbprint <t>] [--timestamp <url>] [--dry] | --profile [--yes] | --check   signed copies (docs/signing.md)
  wezterm take <yyyy-mm-dd> [--dir <folder>]   the day's nightly checked, its pins printed (docs/wezterm-nightly.md)
  leopardwm install|remove [--dry]   the tiler for the whole machine, as administrator (docs/leopardwm.md)
'@

function Invoke-ScanCommand([string[]]$Argv) {
    $paths = @(); $staged = $false; $range = $null; $self = $false
    for ($i = 0; $i -lt $Argv.Count; $i++) {
        switch ($Argv[$i]) {
            '--help' { 'usage: kitx scan [--staged] [--messages <range>] [--self-test] [paths...]'; exit 0 }
            '--staged' { $staged = $true }
            '--self-test' { $self = $true }
            '--messages' {
                if ($i + 1 -ge $Argv.Count) { Stop-Kit 'run scan' '--messages needs a range' 2 }
                $range = $Argv[++$i]
            }
            default {
                if ($Argv[$i].StartsWith('--')) { Stop-Kit 'run scan' "no option '$($Argv[$i])'" 2 }
                $paths += $Argv[$i]
            }
        }
    }
    if ($self) {
        # Known-bad lines must be caught, known-good ones passed.
        $tmp = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "kitx-$([guid]::NewGuid())")
        try {
            $bad = Join-Path $tmp 'bad.txt'; $good = Join-Path $tmp 'good.txt'
            Set-Content $bad @('host 10.1.2.3', 'mail someone@corp.example')  # kit-scan:ok
            Set-Content $good @('mail user@example.com', 'wiscokit')
            $nb = @(Invoke-KitScan -Paths $bad).Count; $ng = @(Invoke-KitScan -Paths $good).Count
            if ($nb -ne 2 -or $ng -ne 0) { Stop-Kit 'run the scan self-test' "bad file gave $nb hits (want 2), good file $ng (want 0)" 1 }
            'kitx: scan self-test passed'; exit 0
        } finally { Remove-Item -Recurse -Force $tmp }
    }
    try { $hits = @(Invoke-KitScan -Paths $paths -Staged:$staged -Messages $range) }
    catch { Stop-Kit 'scan' $_.Exception.Message 1 }
    foreach ($h in $hits) { "$($h.File):$($h.Line): $($h.Pattern)" }
    if ($hits.Count -gt 0) { [Console]::Error.WriteLine("kitx: scan: $($hits.Count) hit(s) of a site's values"); exit 1 }
    exit 0
}

function Invoke-DoctorCommand([string[]]$Argv) {
    $json = $false
    foreach ($a in $Argv) {
        switch ($a) {
            '--help' { 'usage: kitx doctor [--json]'; exit 0 }
            '--json' { $json = $true }
            default { Stop-Kit 'run doctor' "no option '$a'" 2 }
        }
    }
    $rows = @(Get-KitDoctorRow)
    if ($json) { ConvertTo-Json -InputObject $rows -Depth 3 }
    else { $rows | Format-Table -AutoSize Name, State, Detail | Out-String -Width 200 | ForEach-Object { $_.TrimEnd() } }
    if ($rows | Where-Object { $_.State -in 'missing', 'stale' }) { exit 1 }
    exit 0
}

function Invoke-StatusCommand([string[]]$Argv) {
    foreach ($a in $Argv) {
        if ($a -eq '--help') { 'usage: kitx status'; exit 0 }
        Stop-Kit 'run status' "no option '$a'" 2
    }
    $lines = Get-KitStatusLine
    if ($lines.Count -eq 0) { 'nothing to do: every file is as the kit writes it' } else { $lines }
    $d = Get-KitData
    if ($d.ContainsKey('secrets') -and $d.secrets -eq 'bitwarden') {
        'secrets not read: a file holding one was not compared (chezmoi apply reads it; docs/secrets.md)'
    }
    exit 0
}

function Invoke-PkgCommand {
    # The lines stream as they come (winget configure can take many minutes) and the exit code comes last: $rc is
    # set inside ForEach-Object, which runs in this scope (the analyzer can't see that).
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
    param([string[]]$Argv)
    $dry = $false; $what = 'tools'
    foreach ($a in $Argv) {
        switch ($a) {
            '--help' { 'usage: kitx pkg [--dry] [vscode]'; exit 0 }
            '--dry' { $dry = $true }
            'vscode' { $what = 'vscode' }
            default { Stop-Kit 'run pkg' "no option '$a'" 2 }
        }
    }
    $rc = 0
    if ($what -eq 'vscode') { Invoke-KitPkgVscode -Dry:$dry | ForEach-Object { if ($_ -is [int]) { $rc = $_ } else { $_ } }; exit $rc }
    $d = Get-KitData
    if ($d.ContainsKey('skip') -and @($d.skip) -contains 'packages') { "kitx: pkg: skip has packages: the packages are a site's to install"; exit 0 }
    if ($IsWindows) {
        $files = @(Join-Path (Get-KitRoot) 'packages/windows.dsc.yaml')
        if ($d.ContainsKey('secrets') -and $d.secrets -eq 'bitwarden') { $files += Join-Path (Get-KitRoot) 'packages/windows-secrets.dsc.yaml' }
        Invoke-KitPkgWindows -Dry:$dry -Files $files | ForEach-Object { if ($_ -is [int]) { $rc = $_ } else { $_ } }
        # the kit's own releases (packages/windows.json): after winget, which brings what they need
        $desktop = -not $d.ContainsKey('desktop') -or [bool]$d.desktop
        $o = @{ Winget = (Get-KitWinget) }
        Invoke-KitPkgWinRelease -Dry:$dry -Desktop $desktop -Data $d -Path (Join-Path (Get-KitRoot) 'packages/windows.json') -Options $o |
            ForEach-Object { if ($_ -is [int]) { if ($_ -ne 0) { $rc = $_ } } else { $_ } }
        exit $rc
    }
    $desktop = $d.ContainsKey('desktop') -and [bool]$d.desktop
    $secrets = $d.ContainsKey('secrets') -and $d.secrets -eq 'bitwarden'
    Invoke-KitPkgLinux -Dry:$dry -Desktop $desktop -Secrets $secrets | ForEach-Object { if ($_ -is [int]) { $rc = $_ } else { $_ } }
    exit $rc
}

function Read-WtOption([string]$Name, [string[]]$Argv) {
    # The options wt-actions and wt-profiles share, as the parameters of their functions.
    $dry = $false; $remove = $false; $path = $null
    for ($i = 0; $i -lt $Argv.Count; $i++) {
        switch ($Argv[$i]) {
            '--help' { "usage: kitx $Name [--dry] [--remove] [--path <settings.json>]"; exit 0 }
            '--dry' { $dry = $true }
            '--remove' { $remove = $true }
            '--path' {
                if ($i + 1 -ge $Argv.Count) { Stop-Kit "run $Name" '--path needs a file' 2 }
                $path = $Argv[++$i]
            }
            default { Stop-Kit "run $Name" "no option '$($Argv[$i])'" 2 }
        }
    }
    @{ Path = $path; Dry = $dry; Remove = $remove }
}

function Invoke-ConsoleCommand([string[]]$Argv) {
    $dry = $false; $remove = $false
    foreach ($a in $Argv) {
        switch ($a) {
            '--help' { 'usage: kitx console [--dry] [--remove]'; exit 0 }
            '--dry' { $dry = $true }
            '--remove' { $remove = $true }
            default { Stop-Kit 'run console' "no option '$a'" 2 }
        }
    }
    Invoke-KitConsole -Dry:$dry -Remove:$remove
    exit 0
}

function Invoke-KeysCommand([string[]]$Argv) {
    $use = 'usage: kitx keys render [--dry] | check | show [<app>] [--all] | step <app> [<n>]'
    $apps = @('wezterm', 'psreadline', 'vscode', 'leopardwm')
    if ($Argv.Count -eq 0 -or $Argv[0] -in '--help', '-h') { $use; exit $(if ($Argv.Count) { 0 } else { 2 }) }
    $sub = $Argv[0]; $rest = @($Argv | Select-Object -Skip 1)
    switch ($sub) {
        'render' {
            $dry = $false
            foreach ($a in $rest) { if ($a -eq '--dry') { $dry = $true } else { Stop-Kit 'render keys' "no option '$a'" 2 } }
            $bad = @(Test-KitKeys)
            if ($bad.Count) { foreach ($b in $bad) { [Console]::Error.WriteLine("kitx: render keys: $b") }; exit 1 }
            $changed = @(Export-KitKeys -Dry:$dry)
            if (-not $changed.Count) { 'nothing to change: the generated files are current'; exit 0 }
            foreach ($c in $changed) { if ($dry) { "would write $c" } else { "wrote $c" } }
            exit 0
        }
        'check' {
            $dir = $null
            for ($i = 0; $i -lt $rest.Count; $i++) {
                if ($rest[$i] -eq '--dir' -and $i + 1 -lt $rest.Count) { $dir = $rest[++$i] } else { Stop-Kit 'check keys' "no option '$($rest[$i])'" 2 }
            }
            $bad = @(if ($dir) { Test-KitKeys -Dir $dir } else { Test-KitKeys })
            if (-not $dir) { $bad += @(Export-KitKeys -Dry | ForEach-Object { "$_ is stale: run kitx keys render" }) }
            if ($bad.Count) { foreach ($b in $bad) { [Console]::Error.WriteLine("kitx: check keys: $b") }; exit 1 }
            'the keys are fine: the data, and the generated files current'
            exit 0
        }
        'show' {
            $all = $false; $app = $null
            foreach ($a in $rest) {
                if ($a -eq '--all') { $all = $true }
                elseif ($a.StartsWith('-')) { Stop-Kit 'show keys' "no option '$a'" 2 }
                elseif ($app) { Stop-Kit 'show keys' 'one app at a time' 2 }
                else { $app = $a }
            }
            if ($app -and $app -notin $apps) { Stop-Kit 'show keys' "no app '$app' ($($apps -join ', '))" 2 }
            $first = $true
            foreach ($a in $(if ($app) { @($app) } else { $apps })) {
                if (-not $first) { '' }; $first = $false
                try { $step = Get-KitStep $a } catch { Stop-Kit 'show keys' $_.Exception.Message 1 }
                Get-KitKeysShow -Data (Get-KitKeys $a) -Step $step -All:$all
            }
            exit 0
        }
        'step' {
            if ($rest.Count -lt 1 -or $rest.Count -gt 2) { Stop-Kit 'set the step' 'kitx keys step <app> [<n>]' 2 }
            $app = $rest[0]
            if ($app -notin $apps) { Stop-Kit 'set the step' "no app '$app' ($($apps -join ', '))" 2 }
            if ($rest.Count -eq 1) { try { Get-KitStep $app } catch { Stop-Kit 'read the step' $_.Exception.Message 1 }; exit 0 }
            $n = 0
            if (-not [int]::TryParse($rest[1], [ref]$n) -or $n -lt 1 -or $n -gt 5) { Stop-Kit 'set the step' "${app}: $($rest[1]) isn't a step 1 to 5" 2 }
            try { Set-KitStep -App $app -Step $n } catch { Stop-Kit 'set the step' $_.Exception.Message 1 }
            "$app at step $n ($(Get-KitStepsPath))"
            exit 0
        }
        default { Stop-Kit 'run keys' "no command '$sub' ($use)" 2 }
    }
}

function Invoke-SignCommand([string[]]$Argv) {
    $use = 'usage: kitx sign [--thumbprint <t>] [--timestamp <url>] [--dry] | kitx sign --profile [--yes] [--thumbprint <t>] [--timestamp <url>] | kitx sign --check'
    $thumb = $null; $ts = $null; $dry = $false; $prof = $false; $yes = $false; $check = $false
    for ($i = 0; $i -lt $Argv.Count; $i++) {
        switch ($Argv[$i]) {
            { $_ -in '--help', '-h' } { $use; exit 0 }
            '--dry' { $dry = $true }
            '--profile' { $prof = $true }
            '--yes' { $yes = $true }
            '--check' { $check = $true }
            { $_ -in '--thumbprint', '--timestamp' } {
                if ($i + 1 -ge $Argv.Count) { Stop-Kit 'sign' "$($Argv[$i]) needs a value" 2 }
                if ($Argv[$i] -eq '--thumbprint') { $thumb = $Argv[++$i].ToUpperInvariant() } else { $ts = $Argv[++$i] }
            }
            default { Stop-Kit 'sign' "no option '$($Argv[$i])' ($use)" 2 }
        }
    }
    if ($check -and ($prof -or $dry -or $yes -or $thumb -or $ts)) { Stop-Kit 'sign' "--check takes no other option ($use)" 2 }
    if ($yes -and -not $prof) { Stop-Kit 'sign' "--yes goes with --profile ($use)" 2 }
    if ($prof -and $dry) { Stop-Kit 'sign' "--dry is for the copies; --profile says what it vouches for before it asks ($use)" 2 }
    $dir = Get-KitSignDir
    $profiles = @(if ($IsWindows) {
            foreach ($sh in 'pwsh', 'powershell.exe') {
                if (Get-Command $sh -CommandType Application -ErrorAction SilentlyContinue) {
                    $p = Get-KitProfilePath $sh
                    if ($p -and (Test-Path -LiteralPath $p)) { $p }
                }
            }
        })
    if ($check) {
        if (-not $IsWindows) { 'nothing to check: execution policies and signatures are Windows''s'; exit 0 }
        try { $problems = @(Test-KitSigned -Source $dir.Source -Dest $dir.Dest) + @(foreach ($p in $profiles) { Test-KitProfileSigned $p }) }
        catch { Stop-Kit 'check the signatures' $_.Exception.Message 1 }
        foreach ($p in $problems) { if ($p.Kind -eq 'untrusted') { "note: $($p.Line)" } else { $p.Line } }
        if (@($problems | Where-Object Kind -ne 'untrusted').Count) { exit 1 }
        if (-not $problems.Count) { 'every signed copy is current, and the profiles are signed' }
        exit 0
    }
    try { $cert = Get-KitSignCert -Thumbprint $thumb } catch { Stop-Kit 'sign' $_.Exception.Message 1 }
    if ($prof) {
        if (-not $profiles.Count) { Stop-Kit 'sign the profile' 'no profile file to sign' 1 }
        foreach ($p in $profiles) {
            "Signing $p vouches for all of it, signed by $($cert.Subject):"
            foreach ($l in Get-KitVouch $p) { "  $l" }
        }
        if (-not $yes) {
            if ([Console]::IsInputRedirected) { Stop-Kit 'sign the profile' 'no one to answer the question: --yes signs without it' 2 }
            $a = Read-Host 'Sign it? [y/N]'
            if ($a -notmatch '^(y|yes)$') { 'not signed'; exit 0 }
        }
        foreach ($p in $profiles) {
            try { Invoke-KitSignProfile -Path $p -Certificate $cert -Timestamp $ts } catch { Stop-Kit 'sign the profile' $_.Exception.Message 1 }
            "signed $p"
        }
        exit 0
    }
    try { $lines = @(Invoke-KitSign -Source $dir.Source -Dest $dir.Dest -Certificate $cert -Timestamp $ts -Dry:$dry) }
    catch { Stop-Kit 'sign' $_.Exception.Message 1 }
    if (-not $lines.Count) { "nothing to sign: every copy in $($dir.Dest) is current" } else { $lines }
    exit 0
}

function Invoke-WezTermCommand([string[]]$Argv) {
    $use = 'usage: kitx wezterm take <yyyy-mm-dd> [--dir <folder>]'
    if ($Argv.Count -eq 0 -or $Argv[0] -in '--help', '-h') { $use; exit $(if ($Argv.Count) { 0 } else { 2 }) }
    if ($Argv[0] -ne 'take') { Stop-Kit 'run wezterm' "no subcommand '$($Argv[0])' ($use)" 2 }
    $date = $null; $out = $null
    for ($i = 1; $i -lt $Argv.Count; $i++) {
        switch ($Argv[$i]) {
            '--dir' {
                if ($i + 1 -ge $Argv.Count) { Stop-Kit 'take the nightly' '--dir needs a folder' 2 }
                $out = $Argv[++$i]
            }
            default {
                if ($Argv[$i].StartsWith('--') -or $date) { Stop-Kit 'take the nightly' "no option '$($Argv[$i])' ($use)" 2 }
                $date = $Argv[$i]
            }
        }
    }
    if (-not $date) { Stop-Kit 'take the nightly' "the build's day is needed ($use)" 2 }
    if ($date -notmatch '^\d{4}-\d{2}-\d{2}$') { Stop-Kit 'take the nightly' "the date is yyyy-mm-dd, not '$date'" 2 }
    $p = @{ Date = $date }; if ($out) { $p.Out = $out }
    if ($env:KIT_WEZTERM_API) { $p.Api = $env:KIT_WEZTERM_API }  # tests: a release's JSON on disk
    try { $r = Invoke-KitWezTermTake @p } catch { Stop-Kit 'take the nightly' $_.Exception.Message 1 }
    $r.Lines
    exit 0
}

function Invoke-MachineToolCommand([string]$Name, [string[]]$Argv) {
    # kitx <name> install|remove [--dry]: a machine-scope tool of packages/windows.json, in an elevated prompt.
    $use = "usage: kitx $Name install|remove [--dry]   (run in PowerShell as administrator)"
    if ($Argv.Count -eq 0 -or $Argv[0] -in '--help', '-h') { $use; exit $(if ($Argv.Count) { 0 } else { 2 }) }
    $sub = $Argv[0]; $dry = $false
    if ($sub -notin 'install', 'remove') { Stop-Kit "run $Name" "no subcommand '$sub' ($use)" 2 }
    foreach ($a in @($Argv | Select-Object -Skip 1)) {
        if ($a -eq '--dry' -and $sub -eq 'install') { $dry = $true } else { Stop-Kit "run $Name" "no option '$a' ($use)" 2 }
    }
    if (-not $IsWindows) { Stop-Kit "$sub $Name" "it is a Windows program" 2 }
    $t = (Get-Content -Raw (Join-Path (Get-KitRoot) 'packages/windows.json') | ConvertFrom-Json).tools | Where-Object { $_.name -eq $Name -and $_.scope -eq 'machine' }
    if (-not $t) { Stop-Kit "$sub $Name" "no machine-scope tool $Name in packages/windows.json" 2 }
    if (-not $dry -and -not (Test-KitElevated)) { Stop-Kit "$sub $Name" 'it changes the whole machine: run in PowerShell as administrator' 2 }
    $lines = @(if ($sub -eq 'install') { Install-KitMachineRelease -Tool $t -Dry:$dry } else { Remove-KitMachineRelease -Tool $t })
    $lines
    if ($lines.Count -and $lines[-1] -match '^[^:]+: couldn''t: ') { exit 1 }
    exit 0
}

switch ($Command) {
    { $_ -in $null, '', '--help', '-h', 'help' } { $usage; exit 0 }
    'scan' { Invoke-ScanCommand $Rest }
    'doctor' { Invoke-DoctorCommand $Rest }
    'status' { Invoke-StatusCommand $Rest }
    'pkg' { Invoke-PkgCommand $Rest }
    'wt-actions' { if ($Rest -contains '--help') { Read-WtOption $Command $Rest }; $o = Read-WtOption $Command $Rest; Invoke-KitWtAction @o; exit 0 }
    'wt-profiles' { if ($Rest -contains '--help') { Read-WtOption $Command $Rest }; $o = Read-WtOption $Command $Rest; Invoke-KitWtProfile @o; exit 0 }
    'console' { Invoke-ConsoleCommand $Rest }
    'keys' { Invoke-KeysCommand $Rest }
    'sign' { Invoke-SignCommand $Rest }
    'wezterm' { Invoke-WezTermCommand $Rest }
    'leopardwm' { Invoke-MachineToolCommand 'leopardwm' $Rest }
    default { Stop-Kit 'run a command' "no command '$Command'" 2 }
}
