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

$usage = @'
usage: kitx <command> [args]
  scan [--staged] [--messages <range>] [--self-test] [paths...]   look for values of a site (exit 1 on a hit)
  doctor [--json]      what the kit relies on, a row each (exit 1 when one is missing or stale)
  status               what changed since the last apply, and who changed it
  pkg [--dry] [vscode] the kit's packages, or VS Code's extensions (exit 1 when one couldn't be installed)
  wt-actions [--dry] [--remove] [--path <settings.json>]   Shift+Enter in Windows Terminal sends Esc+Enter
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
        exit $rc
    }
    $desktop = $d.ContainsKey('desktop') -and [bool]$d.desktop
    Invoke-KitPkgLinux -Dry:$dry -Desktop $desktop | ForEach-Object { if ($_ -is [int]) { $rc = $_ } else { $_ } }
    exit $rc
}

function Invoke-WtActionsCommand([string[]]$Argv) {
    $dry = $false; $remove = $false; $path = $null
    for ($i = 0; $i -lt $Argv.Count; $i++) {
        switch ($Argv[$i]) {
            '--help' { 'usage: kitx wt-actions [--dry] [--remove] [--path <settings.json>]'; exit 0 }
            '--dry' { $dry = $true }
            '--remove' { $remove = $true }
            '--path' {
                if ($i + 1 -ge $Argv.Count) { Stop-Kit 'run wt-actions' '--path needs a file' 2 }
                $path = $Argv[++$i]
            }
            default { Stop-Kit 'run wt-actions' "no option '$($Argv[$i])'" 2 }
        }
    }
    Invoke-KitWtAction -Path $path -Dry:$dry -Remove:$remove
    exit 0
}

switch ($Command) {
    { $_ -in $null, '', '--help', '-h', 'help' } { $usage; exit 0 }
    'scan' { Invoke-ScanCommand $Rest }
    'doctor' { Invoke-DoctorCommand $Rest }
    'status' { Invoke-StatusCommand $Rest }
    'pkg' { Invoke-PkgCommand $Rest }
    'wt-actions' { Invoke-WtActionsCommand $Rest }
    default { Stop-Kit 'run a command' "no command '$Command'" 2 }
}
