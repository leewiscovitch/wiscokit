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

Export-ModuleMember -Function Stop-Kit, Get-KitRoot, Get-KitChezmoi, Get-KitData
