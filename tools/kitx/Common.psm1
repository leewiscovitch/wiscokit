# Shared helpers of kitx.
Set-StrictMode -Version Latest

function Stop-Kit {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseShouldProcessForStateChangingFunctions", "")]
    [CmdletBinding()]
    # Writes `kitx: <operation>: <cause>` to stderr and exits (0 done, 1 a check failed, 2 wrong use).
    param([Parameter(Mandatory)][string]$Operation, [Parameter(Mandatory)][string]$Cause, [int]$Code = 1)
    [Console]::Error.WriteLine("kitx: ${Operation}: ${Cause}")
    exit $Code
}

function Get-KitRoot {
    # The repository's root, from this file's place (tools/kitx/Common.psm1).
    (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path
}

function Get-KitChezmoi {
    # chezmoi's path: KIT_CHEZMOI when set (tests, a chezmoi outside the PATH), else the PATH's; $null when neither.
    if ($env:KIT_CHEZMOI) { return $env:KIT_CHEZMOI }
    $c = Get-Command chezmoi -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { $c.Source } else { $null }
}

function Get-KitData {
    # chezmoi's [data.kit] table as a hashtable.
    $cz = Get-KitChezmoi
    if (-not $cz) { Stop-Kit 'read the kit data' "chezmoi isn't installed" }
    $json = & $cz data --format json 2>&1
    if ($LASTEXITCODE -ne 0) { Stop-Kit 'read the kit data' "chezmoi data exited $LASTEXITCODE" }
    $all = ($json -join "`n") | ConvertFrom-Json -AsHashtable
    if ($all.ContainsKey('kit')) { return $all['kit'] }
    @{}
}

function Copy-KitUrl {
    # A URL or a local path (file://, or a plain path: the tests) into a file.
    param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$OutFile)
    if ($Url -match '^https?://') {
        $saved = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'  # the bar slows a big download down
        try { Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -TimeoutSec 900 -ErrorAction Stop }
        catch { throw "download ${Url}: $($_.Exception.Message)" }
        finally { $ProgressPreference = $saved }
    } else {
        $p = $Url -replace '^file://', ''
        if (-not (Test-Path -LiteralPath $p)) { throw "download ${Url}: no such file" }
        try { Copy-Item -LiteralPath $p $OutFile -ErrorAction Stop } catch { throw "download ${Url}: $($_.Exception.Message)" }
    }
}

function Get-KitPathWith {
    # A PATH's text with $Dir added at its end, every part it has kept as written (%NAME% too); nothing when $Dir is on it.
    param([AllowEmptyString()][string]$Path, [Parameter(Mandatory)][string]$Dir)
    $parts = @($Path -split ';' | Where-Object { $_ })
    foreach ($p in $parts) {
        $full = [regex]::Replace($p, '%([^%]+)%', { param($m) $v = [Environment]::GetEnvironmentVariable($m.Groups[1].Value); if ($null -ne $v) { $v } else { $m.Value } })
        if ($full.TrimEnd('\', '/') -eq $Dir.TrimEnd('\', '/')) { return }
    }
    (@($parts) + $Dir) -join ';'
}

function Add-KitUserPath {
    # $Dir on the user's PATH in the registry (HKCU\$SubKey), the value's kind and its %NAME% parts kept; a line when it changed.
    param([Parameter(Mandatory)][string]$Dir, [string]$SubKey = 'Environment')
    $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($SubKey, $true)
    if (-not $k) { throw "no key HKCU\$SubKey" }
    try {
        $new = Get-KitPathWith -Path ([string]$k.GetValue('Path', '', 'DoNotExpandEnvironmentNames')) -Dir $Dir
        if (-not $new) { return }
        $kind = if ($k.GetValueNames() -contains 'Path') { $k.GetValueKind('Path') } else { [Microsoft.Win32.RegistryValueKind]::ExpandString }
        $k.SetValue('Path', $new, $kind)
    } finally { $k.Dispose() }
    # .NET tells the running programs that the environment changed when it writes a variable: this one is never there.
    [Environment]::SetEnvironmentVariable('WISCOKIT_NONE', $null, 'User')
    "$Dir is on the user's PATH (a new shell sees it)"
}

Export-ModuleMember -Function Stop-Kit, Get-KitRoot, Get-KitChezmoi, Get-KitData, Copy-KitUrl, Get-KitPathWith, Add-KitUserPath
