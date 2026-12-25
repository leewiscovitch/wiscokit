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

function Get-KitData {
    # chezmoi's [data.kit] table as a hashtable.
    if (-not (Get-Command chezmoi -ErrorAction SilentlyContinue)) {
        Stop-Kit 'read the kit data' "chezmoi isn't installed"
    }
    $json = & chezmoi data --format json 2>&1
    if ($LASTEXITCODE -ne 0) { Stop-Kit 'read the kit data' "chezmoi data exited $LASTEXITCODE" }
    $all = ($json -join "`n") | ConvertFrom-Json -AsHashtable
    if ($all.ContainsKey('kit')) { return $all['kit'] }
    @{}
}

Export-ModuleMember -Function Stop-Kit, Get-KitRoot, Get-KitData
