# Windows' default terminal application, set to the plain console (Windows Console Host) for the user: a script's
# short-lived window is then one LeopardWM can tell from Windows Terminal and leave alone (docs/leopardwm.md "Script
# windows"). kitx console sets it, --remove puts back what was there.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')

# The two values Windows reads at each new console window; one id in both is the plain console, no values or zeros
# "Let Windows decide" (microsoft/terminal, src/propslib/DelegationConfig.hpp).
$script:Values = 'DelegationConsole', 'DelegationTerminal'
$script:Plain = '{B23D10C0-E52E-411E-9D5B-C09FDF709C7D}'
$script:Names = @{
    '{B23D10C0-E52E-411E-9D5B-C09FDF709C7D}' = 'the plain console'
    '{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}' = 'Windows Terminal'
    '{00000000-0000-0000-0000-000000000000}' = '"Let Windows decide"'
}
$script:SubKey = 'Console\%%Startup'
$script:Record = 'Software\wiscokit\Console'

function Read-KitConsoleKey([string]$SubKey) {
    # The two values under HKCU\$SubKey, '' for one that isn't there; $null without the key.
    $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($SubKey)
    if (-not $k) { return $null }
    try { $o = @{}; foreach ($n in $script:Values) { $o[$n] = [string]$k.GetValue($n, '') }; $o } finally { $k.Dispose() }
}

function Write-KitConsoleKey([string]$SubKey, [hashtable]$To, [switch]$KeepEmpty) {
    # The two values written; an empty one is taken out, unless -KeepEmpty (the record says with it "was not there").
    $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($SubKey)
    try {
        foreach ($n in $script:Values) {
            if ($To[$n] -or $KeepEmpty) { $k.SetValue($n, $To[$n], 'String') } else { $k.DeleteValue($n, $false) }
        }
    } finally { $k.Dispose() }
}

function Test-KitConsolePlain($Now) { $Now -and -not @($script:Values | Where-Object { $Now[$_] -ne $script:Plain }).Count }

function Get-KitConsoleName($Now) {
    $id = if ($Now) { $Now['DelegationTerminal'] } else { '' }
    if (-not $id) { 'not set' } elseif ($script:Names.ContainsKey($id)) { $script:Names[$id] } else { $id }
}

function Invoke-KitConsole {
    # The plain console as the default terminal (or with -Remove, what the kit found put back); -Dry says it only.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param([switch]$Dry, [switch]$Remove, [string]$SubKey = $script:SubKey, [string]$Record = $script:Record)
    if (-not $IsWindows) { Stop-Kit 'set the default terminal' 'it is a Windows setting' 2 }
    $now = Read-KitConsoleKey $SubKey
    $plain = Test-KitConsolePlain $now
    if (-not $Remove) {
        if ($plain) { 'nothing to change: the default terminal is the plain console'; return }
        $say = "make the plain console the default terminal (it was $(Get-KitConsoleName $now))"
        if ($Dry) { "would $say"; return }
        # The record first: a write that stops half way can still be taken back.
        $was = @{}; foreach ($n in $script:Values) { $was[$n] = if ($now) { $now[$n] } else { '' } }
        Write-KitConsoleKey $Record $was -KeepEmpty
        $to = @{}; foreach ($n in $script:Values) { $to[$n] = $script:Plain }
        Write-KitConsoleKey $SubKey $to
        "done: $say"
        return
    }
    $was = Read-KitConsoleKey $Record
    if (-not $was) { "nothing to change: the default terminal isn't the kit's"; return }
    if (-not $plain) {
        $say = "keep the default terminal chosen since: $(Get-KitConsoleName $now)"
        if ($Dry) { "would $say"; return }
    } else {
        $say = "put the default terminal back: $(Get-KitConsoleName $was)"
        if ($Dry) { "would $say"; return }
        Write-KitConsoleKey $SubKey $was
    }
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($Record, $false)
    "done: $say"
}

function Get-KitConsoleRow {
    # kitx doctor's row. A difference is a warning: the person may have chosen another terminal since.
    param([Parameter(Mandatory)][hashtable]$Data, [string]$SubKey = $script:SubKey,
        [bool]$Installed = (Test-Path -LiteralPath (Join-Path "$env:ProgramFiles" 'LeopardWM' 'lwm.exe')))
    $row = { param($S, $D) [pscustomobject]@{ Name = 'plain console'; State = $S; Detail = $D } }
    if ($Data['leopardwm'] -ne 'on') { return & $row 'off' 'only with leopardwm on' }
    if ($Data['plain_console'] -ne 'on') { return & $row 'off' 'plain_console is off' }
    if (-not $Installed) { return & $row 'off' "LeopardWM isn't installed" }
    $now = Read-KitConsoleKey $SubKey
    if (Test-KitConsolePlain $now) { return & $row 'ok' 'the default terminal' }
    & $row 'warn' "the default terminal is another ($(Get-KitConsoleName $now)): kitx console sets it"
}

Export-ModuleMember -Function Invoke-KitConsole, Get-KitConsoleRow
