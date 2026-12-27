# kitx status: chezmoi status in words (each changed target and who changed it), and the profiles' blocks.
# Files holding a secret are not compared (docs/secrets.md).
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Common.psm1')
Import-Module (Join-Path $PSScriptRoot 'Block.psm1')
Import-Module (Join-Path $PSScriptRoot 'Doctor.psm1')
Import-Module (Join-Path $PSScriptRoot 'Sign.psm1')

$script:Here = @{ 'A' = 'made here since the kit last wrote it'; 'D' = 'deleted here since the kit last wrote it'; 'M' = 'changed here since the kit last wrote it' }
$script:Kit = @{ 'A' = 'the next apply adds it'; 'D' = 'the next apply deletes it'; 'M' = 'the next apply changes it (chezmoi diff shows how)'; 'R' = 'the next apply runs this script' }

function ConvertTo-KitStatusWord {
    # One line of `chezmoi status` ("XY path": X what changed here since chezmoi last wrote it, Y what an apply
    # would do) in words.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Line)
    if ($Line -notmatch '^(.)(.) (.+)$') { return "${Line}: not understood (chezmoi status changed its form?)" }
    $x = $Matches[1]; $y = $Matches[2]; $path = $Matches[3]
    $words = @()
    if ($x -ne ' ') { $words += $(if ($script:Here.ContainsKey($x)) { $script:Here[$x] } else { "'$x' here" }) }
    if ($y -ne ' ') { $words += $(if ($script:Kit.ContainsKey($y)) { $script:Kit[$y] } else { "'$y' by the kit" }) }
    "${path}: $($words -join '; ')"
}

function Get-KitStatusLine {
    # The status lines; an empty list when every file is as the kit writes it.
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    $cz = Get-KitChezmoi
    if (-not $cz) { Stop-Kit 'read the status' "chezmoi isn't installed" }
    # --skip-secrets: a status never asks bw for an item (it works with bw locked, and prints no value); a file
    # holding a secret is then not compared, and kitx status says so
    $out = & $cz status --skip-secrets 2>&1
    if ($LASTEXITCODE -ne 0) { Stop-Kit 'read the status' "chezmoi status: $(($out | Select-Object -Last 1))" }
    $lines = @($out | Where-Object { $_ } | ForEach-Object { ConvertTo-KitStatusWord $_.ToString() })
    $eff = Get-KitEffectiveData
    if ($eff.Data -and ($eff.Data.skip -notcontains 'powershell')) {
        $blocks = (Get-Content -Raw (Join-Path (Get-KitRoot) 'home/.chezmoidata/blocks.json') | ConvertFrom-Json).kit_blocks
        $shells = @(@{ Shell = 'pwsh'; Lines = (Get-KitPwshBlockLine -Blocks $blocks -Sign ([bool]$eff.Data.sign)) })
        if ($IsWindows) { $shells += @{ Shell = 'powershell.exe'; Lines = $blocks.powershell } }
        foreach ($sh in $shells) {
            if (-not (Get-Command $sh.Shell -ErrorAction SilentlyContinue)) { continue }
            $p = Get-KitProfilePath $sh.Shell
            if (-not $p) { continue }
            $s = Test-KitBlock -Path $p -Lines ([string[]]$sh.Lines)
            if ($s.State -ne 'ok') { $lines += "${p}: $($s.Detail -replace [regex]::Escape(" in $p"), '') (chezmoi apply puts it back when the profile's folder moved; else first: chezmoi state delete-bucket --bucket=scriptState)" }
        }
    }
    , $lines
}

Export-ModuleMember -Function Get-KitStatusLine, ConvertTo-KitStatusWord
