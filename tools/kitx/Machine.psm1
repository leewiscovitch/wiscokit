# The kit's own Windows releases installed for the whole machine (packages/windows.json, `scope: machine`), today
# LeopardWM (docs/leopardwm.md). Only an elevated prompt runs these: the folder is under %ProgramFiles%, where only
# an administrator can write, so a Defender exclusion of one file there is no hole a user's program can use.
#   Install-KitMachineRelease  the exclusion first (read back), then the zip's hash, the unpack, each pinned file's
#                              hash; a fault undoes the folder and the exclusion. Returns the lines; the last is the
#                              tool's own (ok, installed, would ..., couldn't: <cause>)
#   Remove-KitMachineRelease   its processes stopped, the folder, the PATH entry, the link and the exclusion out
#   Get-KitMachineRow          kitx doctor's rows: the program, running (Windows), its exclusion
# Defender is reached through $Mp, a hashtable of script blocks (Running, Merge, Has, Add, Remove), so tests fake it.
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')   # Copy-KitUrl

function Test-KitElevated {
    # Whether this process runs elevated (an administrator's full token). $false off Windows.
    if (-not $IsWindows) { return $false }
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    ([Security.Principal.WindowsPrincipal]::new($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-KitMp {
    # Defender's calls, real. Running: real-time Defender is the antivirus in force. Merge: local exclusions count
    # (a policy's DisableLocalAdminMerge = 1 makes them ignored). Has: the path is in the exclusion list (elevated).
    @{
        Running = { try { (Get-MpComputerStatus -ErrorAction Stop).AMRunningMode -eq 'Normal' } catch { $false } }
        Merge = {
            $k = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender'
            $v = (Get-ItemProperty -LiteralPath $k -Name DisableLocalAdminMerge -ErrorAction SilentlyContinue)
            -not ($v -and $v.DisableLocalAdminMerge -eq 1)
        }
        Has = { param($p) @((Get-MpPreference -ErrorAction Stop).ExclusionPath) -contains $p }
        Add = { param($p) Add-MpPreference -ExclusionPath $p -ErrorAction Stop }
        Remove = { param($p) Remove-MpPreference -ExclusionPath $p -ErrorAction Stop }
    }
}

function Get-KitMachinePlace {
    # Where a machine-scope tool lives: its folder, its stamp (the pin's sha256), the all-users Start menu.
    param([Parameter(Mandatory)]$Tool,
        [string]$ProgramFiles = $env:ProgramFiles,
        [string]$State = $(if ($env:ProgramData) { Join-Path $env:ProgramData 'wiscokit/pkg' }),
        [string]$StartMenu = $(if ($env:ProgramData) { Join-Path $env:ProgramData 'Microsoft/Windows/Start Menu/Programs' }))
    if (-not $ProgramFiles) { throw "no folder for programs (ProgramFiles isn't set)" }
    if (-not $State) { throw "no folder for the kit's stamps (ProgramData isn't set)" }
    $target = Join-Path $ProgramFiles $Tool.into
    [pscustomobject]@{
        Target = $target
        Stamp = Join-Path $State $Tool.name
        StartMenu = $StartMenu
        Exclude = @(foreach ($f in @($Tool.exclude)) { if ($f) { Join-Path $target $f } })
    }
}

function Get-KitSha256File([string]$Path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant() }

function Test-KitMachineFile {
    # The pinned files' hashes in a folder: $null when all match, else the first fault as a line.
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)]$Tool)
    foreach ($p in $Tool.files.PSObject.Properties) {
        $f = Join-Path $Dir $p.Name
        if (-not (Test-Path -LiteralPath $f)) { return "no $($p.Name)" }
        $got = Get-KitSha256File $f
        if ($got -ne $p.Value) { return "$($p.Name)'s sha256 is $got, the pin says $($p.Value)" }
    }
    $null
}

function Test-KitMachineInstalled {
    # The pin's build is in place: the program, the stamp's sha256, every pinned file's hash.
    param([Parameter(Mandatory)]$Tool, [Parameter(Mandatory)]$Place)
    (Test-Path -LiteralPath (Join-Path $Place.Target $Tool.exe)) -and (Test-Path -LiteralPath $Place.Stamp) -and
        ((Get-Content -LiteralPath $Place.Stamp -TotalCount 1) -eq $Tool.sha256) -and
        -not (Test-KitMachineFile -Dir $Place.Target -Tool $Tool)
}

function Set-KitMachinePath {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'an elevated command a person runs; --dry is its preview')]
    [CmdletBinding()]
    # The folder on (or off) the machine's PATH; a line when it changed.
    param([Parameter(Mandatory)][string]$Dir, [switch]$Remove, [switch]$NoMachinePath)
    if ($NoMachinePath -or -not $IsWindows) { return }
    $p = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $parts = @("$p" -split ';' | Where-Object { $_ })
    if ($Remove) {
        if ($parts -contains $Dir) {
            [Environment]::SetEnvironmentVariable('Path', (@($parts | Where-Object { $_ -ne $Dir })) -join ';', 'Machine')
            "$Dir is off the machine's PATH"
        }
    } elseif ($parts -notcontains $Dir) {
        [Environment]::SetEnvironmentVariable('Path', (@($parts) + $Dir) -join ';', 'Machine')
        "$Dir is on the machine's PATH (a new shell sees it)"
    }
}

function Remove-KitMachineExclusion {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'an elevated command a person runs; --dry is its preview')]
    [CmdletBinding()]
    # Each exclusion out; the faults as lines (nothing thrown: it runs while undoing).
    param([string[]]$Paths, [hashtable]$Mp)
    foreach ($e in $Paths) {
        try { & $Mp.Remove $e } catch { "couldn't remove the Defender exclusion ${e}: $($_.Exception.Message)" }
    }
}

function Install-KitMachineRelease {
    param([Parameter(Mandatory)]$Tool, [switch]$Dry, [hashtable]$Mp = (Get-KitMp), [bool]$Elevated = (Test-KitElevated),
        [string]$ProgramFiles = $env:ProgramFiles, [string]$State, [string]$StartMenu, [switch]$NoMachinePath)
    $n = $Tool.name
    $pp = @{ Tool = $Tool; ProgramFiles = $ProgramFiles }
    if ($PSBoundParameters.ContainsKey('State')) { $pp.State = $State }
    if ($PSBoundParameters.ContainsKey('StartMenu')) { $pp.StartMenu = $StartMenu }
    try { $pl = Get-KitMachinePlace @pp } catch { return "${n}: couldn't: $($_.Exception.Message)" }
    $running = [bool](& $Mp.Running)
    $have = Test-KitMachineInstalled -Tool $Tool -Place $pl
    if ($Dry) {
        if ($running) { foreach ($e in $pl.Exclude) { "${n}: would add the Defender exclusion $e (if it isn't there)" } }
        else { "${n}: Defender isn't the running antivirus: no exclusion" }
        if ($have) { "${n}: ok" } else { "${n}: would install $($Tool.version) into $($pl.Target)" }
        return
    }
    if (-not $Elevated) { return "${n}: couldn't: it installs for the whole machine: run in PowerShell as administrator" }
    # 1. the exclusion, read back, before anything of the program is on disk
    $added = @()
    if ($running -and $pl.Exclude.Count) {
        if (-not (& $Mp.Merge)) { return "${n}: couldn't: a policy makes Defender ignore local exclusions (DisableLocalAdminMerge): nothing installed" }
        foreach ($e in $pl.Exclude) {
            $was = $false; try { $was = [bool](& $Mp.Has $e) } catch { $was = $false }
            if ($was) { continue }
            try { & $Mp.Add $e } catch {
                Remove-KitMachineExclusion -Paths $added -Mp $Mp
                return "${n}: couldn't: add the Defender exclusion ${e}: $($_.Exception.Message)"
            }
            $added += $e
            $ok = $false; try { $ok = [bool](& $Mp.Has $e) } catch { $ok = $false }
            if (-not $ok) {
                Remove-KitMachineExclusion -Paths $added -Mp $Mp
                return "${n}: couldn't: Defender didn't keep the exclusion ${e} (a policy may manage exclusions): nothing installed"
            }
            "${n}: Defender exclusion $e added"
        }
    } elseif (-not $running -and $pl.Exclude.Count) { "${n}: Defender isn't the running antivirus: no exclusion" }
    if ($have) { return "${n}: ok" }
    # 2. the download, its hash, the unpack, each pinned file's hash: all before the old folder goes
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "wiscokit-$n-$([guid]::NewGuid())"
    $null = New-Item -ItemType Directory $tmp
    $undo = { Remove-KitMachineExclusion -Paths $added -Mp $Mp }
    try {
        $zip = Join-Path $tmp ($Tool.url -split '[/\\]')[-1]
        try { Copy-KitUrl $Tool.url $zip } catch { & $undo; return "${n}: couldn't: $($_.Exception.Message)" }
        $got = Get-KitSha256File $zip
        if ($got -ne $Tool.sha256) { & $undo; return "${n}: couldn't: the download's sha256 is $got, the pin says $($Tool.sha256)" }
        try { Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $tmp 'x') -ErrorAction Stop }
        catch { & $undo; return "${n}: couldn't: unpack $(Split-Path $zip -Leaf): $($_.Exception.Message)" }
        $src = Join-Path $tmp 'x' $Tool.dir
        if (-not (Test-Path -LiteralPath (Join-Path $src $Tool.exe))) { & $undo; return "${n}: couldn't: no $($Tool.dir)/$($Tool.exe) in $(Split-Path $zip -Leaf)" }
        $bad = Test-KitMachineFile -Dir $src -Tool $Tool
        if ($bad) { & $undo; return "${n}: couldn't: in the zip, $bad" }
        if (Test-Path -LiteralPath $pl.Target) {
            try { Remove-Item -LiteralPath $pl.Target -Recurse -Force -ErrorAction Stop }
            catch { & $undo; return "${n}: couldn't: remove the old $($pl.Target) (is it running? stop it and run this again): $($_.Exception.Message)" }
        }
        $null = New-Item -ItemType Directory -Force (Split-Path $pl.Target -Parent)
        Copy-Item -LiteralPath $src $pl.Target -Recurse
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    # 3. in place: the hashes again (an antivirus may have taken a file on the way)
    $bad = Test-KitMachineFile -Dir $pl.Target -Tool $Tool
    if ($bad) {
        Remove-Item -LiteralPath $pl.Target -Recurse -Force -ErrorAction SilentlyContinue
        & $undo
        return "${n}: couldn't: in $($pl.Target), $bad (removed)"
    }
    if ($Tool.path) { Set-KitMachinePath -Dir $pl.Target -NoMachinePath:$NoMachinePath }
    if ($Tool.link -and $pl.StartMenu -and $IsWindows) {
        $null = New-Item -ItemType Directory -Force $pl.StartMenu
        $sh = New-Object -ComObject WScript.Shell
        $l = $sh.CreateShortcut((Join-Path $pl.StartMenu "$($Tool.link).lnk"))
        $l.TargetPath = Join-Path $pl.Target $Tool.exe; $l.Save()
    }
    $null = New-Item -ItemType Directory -Force (Split-Path $pl.Stamp -Parent)
    Set-Content -LiteralPath $pl.Stamp $Tool.sha256
    "${n}: installed $($Tool.version) into $($pl.Target)"
}

function Remove-KitMachineRelease {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'an elevated command a person runs; --dry is its preview')]
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool, [hashtable]$Mp = (Get-KitMp), [bool]$Elevated = (Test-KitElevated),
        [string]$ProgramFiles = $env:ProgramFiles, [string]$State, [string]$StartMenu, [switch]$NoMachinePath)
    $n = $Tool.name
    $pp = @{ Tool = $Tool; ProgramFiles = $ProgramFiles }
    if ($PSBoundParameters.ContainsKey('State')) { $pp.State = $State }
    if ($PSBoundParameters.ContainsKey('StartMenu')) { $pp.StartMenu = $StartMenu }
    try { $pl = Get-KitMachinePlace @pp } catch { return "${n}: couldn't: $($_.Exception.Message)" }
    if (-not $Elevated) { return "${n}: couldn't: it is installed for the whole machine: run in PowerShell as administrator" }
    if ($IsWindows) {
        # its processes, by path: every user's (an administrator may stop them)
        Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($pl.Target + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) } |
            ForEach-Object { "${n}: stopped $($_.Name) ($($_.Id))"; Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 500
    }
    if (Test-Path -LiteralPath $pl.Target) {
        try { Remove-Item -LiteralPath $pl.Target -Recurse -Force -ErrorAction Stop; "${n}: removed $($pl.Target)" }
        catch { return "${n}: couldn't: remove $($pl.Target): $($_.Exception.Message)" }
    }
    if ($Tool.path) { Set-KitMachinePath -Dir $pl.Target -Remove -NoMachinePath:$NoMachinePath }
    if ($Tool.link -and $pl.StartMenu) { Remove-Item -LiteralPath (Join-Path $pl.StartMenu "$($Tool.link).lnk") -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $pl.Stamp -ErrorAction SilentlyContinue
    foreach ($e in $pl.Exclude) {
        $has = $false; try { $has = [bool](& $Mp.Has $e) } catch { $has = $false }
        if (-not $has) { continue }
        $f = @(Remove-KitMachineExclusion -Paths $e -Mp $Mp)
        if ($f.Count) { return "${n}: couldn't: $($f[0])" }
        "${n}: Defender exclusion $e removed"
    }
    "${n}: removed"
}

function Get-KitMachineRow {
    # kitx doctor's rows for one machine-scope tool: `<name>` and, where it has one, `<name> exclusion`.
    # Defender's list is read only when elevated; else the exclusion is `not known` (no fault).
    param([Parameter(Mandatory)]$Tool, [hashtable]$Mp = (Get-KitMp), [bool]$Elevated = (Test-KitElevated),
        [string]$ProgramFiles = $env:ProgramFiles, [string]$State, [switch]$Off, [string]$OffWhy = 'off')
    $n = $Tool.name
    if ($Off) { return [pscustomobject]@{ Name = $n; State = 'off'; Detail = $OffWhy } }
    $pp = @{ Tool = $Tool; ProgramFiles = $ProgramFiles }
    if ($PSBoundParameters.ContainsKey('State')) { $pp.State = $State }
    try { $pl = Get-KitMachinePlace @pp } catch { return [pscustomobject]@{ Name = $n; State = 'missing'; Detail = $_.Exception.Message } }
    $cmd = "run in PowerShell as administrator: kitx $n install"
    if (-not (Test-Path -LiteralPath (Join-Path $pl.Target $Tool.exe))) { [pscustomobject]@{ Name = $n; State = 'missing'; Detail = "not in $($pl.Target): $cmd" } }
    elseif (-not (Test-KitMachineInstalled -Tool $Tool -Place $pl)) { [pscustomobject]@{ Name = $n; State = 'stale'; Detail = "not the pin's $($Tool.version): $cmd" } }
    else { [pscustomobject]@{ Name = $n; State = 'ok'; Detail = "$($Tool.version) in $($pl.Target)" } }
    if ($IsWindows -and (Test-Path -LiteralPath (Join-Path $pl.Target $Tool.exe))) {
        # running in this sign-in (a warning: a machine with nobody signed in runs nothing)
        $sid = (Get-Process -Id $PID).SessionId
        $p = @(Get-Process ([IO.Path]::GetFileNameWithoutExtension($Tool.exe)) -ErrorAction SilentlyContinue | Where-Object SessionId -EQ $sid)
        if ($p.Count) { [pscustomobject]@{ Name = "$n running"; State = 'ok'; Detail = "pid $($p[0].Id)" } }
        else { [pscustomobject]@{ Name = "$n running"; State = 'warn'; Detail = "not in this sign-in (session $sid): it starts at the next sign-in" } }
    }
    if (-not $pl.Exclude.Count) { return }
    $name = "$n exclusion"
    if (-not (& $Mp.Running)) { return [pscustomobject]@{ Name = $name; State = 'off'; Detail = "Defender isn't the running antivirus" } }
    if (-not $Elevated) { return [pscustomobject]@{ Name = $name; State = 'unknown'; Detail = "Defender's list is read only from an elevated prompt" } }
    $miss = @(foreach ($e in $pl.Exclude) { $h = $false; try { $h = [bool](& $Mp.Has $e) } catch { $h = $false }; if (-not $h) { $e } })
    if ($miss.Count) { [pscustomobject]@{ Name = $name; State = 'missing'; Detail = "no exclusion for $($miss[0]): $cmd" } }
    else { [pscustomobject]@{ Name = $name; State = 'ok'; Detail = ($pl.Exclude -join ', ') } }
}

Export-ModuleMember -Function Test-KitElevated, Get-KitMp, Get-KitMachinePlace, Install-KitMachineRelease, Remove-KitMachineRelease, Get-KitMachineRow
